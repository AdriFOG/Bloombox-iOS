import SwiftUI
import PhotosUI
import UIKit

/// Full first-launch wizard; preview goes through the same pages but never
/// writes profile/container metadata and never marks onboarding complete.
struct BloomBoxWizardFlowView: View {
    let isPreview: Bool
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = BBWizardProgress()
    @State private var signer = BBSigner.saved ?? (BBSigner.supported ? BBSigner.bari : .side)
    @State private var name = ""
    @State private var accentHex = BloomBoxProfileStore.active.accentHex
    @State private var photo: UIImage?
    @State private var restoredCheckpoint = false
    @State private var finishing = false
    @State private var prepareBari = false
    @Environment(\.colorScheme) private var wizardScheme

    var body: some View {
        Group {
            switch progress.step {
            case .welcome:
                BloomBoxWizardWelcomeView(
                    isPreview: isPreview, accentHex: accentHex,
                    onFinish: { go(.profile) },
                    onClosePreview: onFinish
                )
            case .profile:
                BloomBoxProfileEditorView(
                    name: $name, accentHex: $accentHex, photo: $photo,
                    isPreview: isPreview, isWizardPage: true, isEditing: false,
                    onBack: { go(.welcome) },
                    onContinue: { completeProfile() }
                )
            case .provider:
                signerPage
            case .network:
                BBWizardNetworkView(signer: signer, onBack: { go(.provider) }, onNext: { go(.account) })
            case .account:
                BBWizardAccountView(signer: signer, isPreview: isPreview,
                    onBack: { go(.network) }, onNext: { go(.highlights) })
            case .highlights:
                BloomBoxWizardHighlightsView(
                    accentHex: accentHex,
                    onBack: { go(.account) },
                    onNext: { go(.ram) }
                )
            case .ram, .jit:
                BloomBoxWizardValidationView(reviewRAM: progress.step == .ram,
                    accentHex: accentHex, isPreview: isPreview,
                    onBack: { go(progress.step == .ram ? .highlights : .ram) },
                    onFinish: { go(progress.step == .ram ? .jit : .theme) })
            case .theme:
                BloomBoxWizardThemeChoiceView(
                    selectedID: $progress.selectedTheme, accentHex: accentHex,
                    isPreview: isPreview,
                    onBack: { go(.jit) },
                    onFinish: { go(.wifi) }
                )
            case .wifi, .alerts, .experimental:
                preferences
            case .stores:
                BBWizardStoreChoice(bloom: $progress.showBloomCatalog, accretion: $progress.showAccretionCatalog,
                                    acknowledged: $progress.externalAcknowledged, isPreview: isPreview,
                                    tint: BloomBoxWizardPalette.color(accentHex),
                                    onBack: { go(.wifi) }, onNext: { go(.launcher) })
            case .launcher:
                BloomBoxWizardLauncherChoiceView(
                    selection: $progress.selectedLauncher, autoGameBox: $progress.autoGameBox, accentHex: accentHex,
                    onBack: { go(.stores) },
                    onFinish: {
                        if !isPreview {
                            // Save the theme and profile before the launcher mode.
                            // Pre-existing installs are not changed by wizard previews.
                            let defaults = LiveContainerPreferencesAdapter.defaults
                            defaults.set(progress.selectedTheme, forKey: BloomBoxBundledThemes.chosenKey)
                            BloomBoxProfileStore.finishInitialSetup(
                                name: name, accentHex: accentHex, image: photo)
                            BloomBoxLaunchPreferences.setPreferredMode(
                                progress.selectedLauncher, profileID: BloomBoxUserProfile.primaryID,
                                defaults: defaults)
                            BloomBoxLaunchPreferences.setAutoGameBox(progress.autoGameBox, profileID: BloomBoxUserProfile.primaryID, defaults: defaults)
                            defaults.set(
                                BloomBoxLaunchPreferences.runtimeMode(for: progress.selectedLauncher),
                                forKey: BloomBoxLaunchPreferences.sessionKey)
                            BBExternalStoreConsent.finishWizard(bloom: progress.showBloomCatalog, accretion: progress.showAccretionCatalog,
                                                                acknowledged: progress.externalAcknowledged, preview: isPreview)
                            let standard = UserDefaults.standard
                            standard.set(progress.importantAlerts, forKey: BloomBoxAutomaticPolicy.alertsKey)
                            if standard.object(forKey: BloomBoxAutomaticPolicy.cleanupKey) == nil {
                                standard.set(false, forKey: BloomBoxAutomaticPolicy.cleanupKey)
                            }
                            let updater = BloomBoxUpdater.shared
                            updater.autoInstallStable = false
                            updater.autoDownload = progress.automaticDownloads ?? false
                            updater.wifiOnly = progress.wifi
                            updater.notifyBeta = progress.experimental
                            updater.notifyNightly = progress.experimental
                            if progress.importantAlerts {
                                Task { await updater.requestNotifications() }
                            }
                            finishing = true
                            defaults.removeObject(forKey: BloomBoxAccountPolicy.resumeKey)
                            standard.removeObject(forKey: BBWizardProgress.key)
                        }
                        onFinish()
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            switch progress.step {
            case .provider, .network, .account, .wifi, .alerts, .experimental, .stores:
                ZStack {
                    wizardScheme == .dark ? Color(red: 0.042, green: 0.045, blue: 0.063) :
                        Color(red: 0.977, green: 0.973, blue: 0.985)
                    RadialGradient(colors: [BloomBoxWizardPalette.color(accentHex).opacity(0.16), .clear],
                                   center: .topLeading, startRadius: 12, endRadius: 620)
                    BloomBoxWizardAmbientSymbols(isDark: wizardScheme == .dark, accentHex: accentHex)
                }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            default: EmptyView()
            }
        }
        .id(progress.step)
        .fullScreenCover(isPresented: $prepareBari) {
            BBSigningPanel(route: "setup").ignoresSafeArea()
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: progress.step)
        .onChange(of: progress) { value in
            if restoredCheckpoint && !finishing { value.save(in: .standard, preview: isPreview) }
        }
        .onAppear { restoreAccountCheckpoint() }
    }

    private var signerPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "signature").font(.largeTitle)
                Text("¿Con qué quieres firmar tus apps?").font(.title.bold())
                Text("BariStore usa un panel protegido. SideStore conserva el flujo anterior.")
                BBSignerChoices(selection: $signer)
                if signer == .bari && !isPreview {
                    Text("Al continuar, desbloquea Firmas. BloomBox descargará la última versión verificada de BariStore desde GitHub (barismd) si hace falta.").font(.callout)
                }
                Button {
                    if !isPreview { BBSigner.choose(signer) }
                    progress.provider = signer.rawValue
                    go(.network)
                    prepareBari = signer == .bari && !isPreview
                } label: {
                    Text("Continuar").frame(maxWidth: .infinity, minHeight: 40)
                }.buttonStyle(.borderedProminent)
                .disabled(signer == .bari && !BBSigner.supported)
                .accessibilityIdentifier("bloombox.wizard.provider.next")
                Button("Atrás") { go(.profile) }
            }.padding(24)
        }
    }

    private var preferences: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("07 / 09").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text("Actualizaciones y avisos").font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 16) {
                    Toggle("Descargar actualizaciones de BloomBox", isOn: Binding(
                        get: { progress.automaticDownloads ?? false },
                        set: { progress.automaticDownloads = $0 }))
                    Toggle("Solo mediante Wi-Fi", isOn: $progress.wifi)
                    Text("Se aplica a las descargas de BloomBox. Tú decides cuándo instalar.").font(.footnote).foregroundStyle(.secondary)
                    Divider()
                    Toggle("Avisos importantes", isOn: $progress.importantAlerts)
                    Toggle("Avisos de versiones de prueba", isOn: $progress.experimental)
                    Text("Incluye las versiones Beta y Nightly en los avisos de actualización.").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(18).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                Button { go(.stores) } label: {
                    Text("Continuar").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .accessibilityIdentifier("bloombox.wizard.preference.next")
                Button("Atrás") { go(.theme) }.frame(maxWidth: .infinity)
            }.padding(22)
        }.tint(BloomBoxWizardPalette.color(accentHex))
    }

    @MainActor private func completeProfile() {
        if !isPreview {
            BloomBoxProfileStore.finishInitialSetup(name: name, accentHex: accentHex, image: photo)
        }
        go(.provider)
    }

    private func go(_ step: BBWizardProgress.Step) {
        progress.step = step
        progress.save(in: .standard, preview: isPreview)
    }

    @MainActor private func restoreAccountCheckpoint() {
        guard !restoredCheckpoint else { return }
        restoredCheckpoint = true
        guard !isPreview else { return }
        let defaults = LiveContainerPreferencesAdapter.defaults
        progress = BBWizardProgress.restore(from: .standard, preview: isPreview,
            legacy: defaults.bool(forKey: BloomBoxAccountPolicy.resumeKey),
            savedProvider: BBSigner.saved?.rawValue, supportsBari: BBSigner.supported)
        if signer == .bari && !BBSigner.supported { signer = .side }
        if progress.step != .welcome,
           let profile = BloomBoxProfileStore.profiles.first(where: { $0.id == BloomBoxUserProfile.primaryID }) {
            name = profile.name
            accentHex = profile.accentHex
            photo = BloomBoxProfileStore.photo(for: profile)
        }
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

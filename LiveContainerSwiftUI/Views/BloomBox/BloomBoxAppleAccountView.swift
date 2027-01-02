import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct BloomBoxAppleAccountView: View {
    let accentHex: String
    let isPreview: Bool
    let onBack: (() -> Void)?
    let onNext: (() -> Void)?
    var profile: BloomBoxUserProfile? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("BloomBoxPreferredLanguage", store: LiveContainerPreferencesAdapter.defaults) private var language = "system"
    @State private var state: BloomBoxAccountPolicy.State = .unknown
    @State private var signerSnapshot: BloomSignSnapshot?
    @State private var busy = false
    @State private var prompting = false
    @State private var failure: String?
    @State private var accountVerified = false
    @State private var signOutConfirm = false
    @State private var accountInfo: BloomSignAccountProfile?
    @State private var otherAccountInfo = false
    @State private var showDevices = false
    @State private var anisetteChoice = "automatic"
    @State private var resetAdiConfirm = false
    @State private var resetAdiDone = false
    private let trustedAnisetteServers = [
        "https://new.ani.sidestore.io",
        "https://mac-ani.jkcoxson.com",
        "https://ani.sidestore.io"
    ]
    private var es: Bool { language == "es" || (language == "system" && (Locale.preferredLanguages.first ?? "en").hasPrefix("es")) }
    private func t(_ spanish: String, _ english: String) -> String { BloomBoxL10n.pick(spanish, english, useEnglish: !es) }
    private var tint: Color { BloomBoxWizardPalette.color(accentHex) }
    private var headline: String {
        switch state {
        case .saved: return t("Cuenta guardada", "Saved account")
        case .unavailable: return t("SideStore no incluido", "SideStore not included")
        case .incomplete: return t("Configuración pendiente", "Setup incomplete")
        case .unknown: return t("No se pudo comprobar la cuenta", "Account status unavailable")
        case .notLinked: return t("Sin cuenta vinculada", "No linked account")
        }
    }
    private var detail: String {
        switch state {
        case .saved: return t("SideStore conserva una sesión local. Se comprobará con Apple al usarla.", "SideStore has a saved local session. Apple will validate it when used.")
        case .unavailable: return t("Esta edición no incluye el motor de firma. Puedes seguir usando BloomBox.", "This edition has no bundled signing engine. You can continue using BloomBox.")
        case .incomplete: return t("Hay datos de cuenta, pero falta una sesión completa.", "Some account data exists, but the session is incomplete.")
        case .unknown: return t("Desbloquea el iPhone y vuelve a comprobar la cuenta.", "Unlock your iPhone and check the account again.")
        case .notLinked: return t("Inicia sesión para firmar aplicaciones, renovar firmas y solicitar RAM+.", "Sign in to install apps, refresh signatures and request RAM+.")
        }
    }

    var body: some View {
        ZStack {
            (scheme == .dark ? Color(red: 0.042, green: 0.045, blue: 0.063) : Color(red: 0.977, green: 0.973, blue: 0.985)).ignoresSafeArea()
            RadialGradient(colors: [tint.opacity(0.17), .clear], center: .topLeading, startRadius: 0, endRadius: 470)
                .ignoresSafeArea().allowsHitTesting(false)
            BloomBoxWizardAmbientSymbols(isDark: scheme == .dark, accentHex: accentHex)
                .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            ScrollView {
                if onNext == nil && !isPreview {
                    accountDashboard.padding(18)
                } else {
                VStack(spacing: 20) {
                    if onNext != nil {
                        HStack {
                            Label("BloomBox", systemImage: "sparkle").font(.headline)
                            Spacer()
                            Text("03 / 09").font(.caption.monospacedDigit())
                        }.foregroundStyle(.secondary)
                    }
                    Image(systemName: "person.crop.circle.badge.checkmark")
                        .font(.system(size: 74, weight: .light))
                        .foregroundStyle(tint)
                        .padding(.top, 24)
                    Text(t("Vincula tu cuenta Apple", "Link your Apple Account"))
                        .font(.system(size: 29, weight: .heavy, design: .rounded))
                        .multilineTextAlignment(.center)
                    Text(t("Una cuenta para las firmas de BloomBox y SideStore.", "One account for BloomBox and SideStore signing."))
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: 10) {
                        Label(headline, systemImage: state == .saved ? "checkmark.circle.fill" : "info.circle")
                            .font(.headline).foregroundStyle(state == .saved ? Color.green : tint)
                        Text(detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                    if onNext != nil { wizardAnisetteControls }
                    if onNext == nil, let signerSnapshot { signerStatus(signerSnapshot) }
                    if state != .unavailable {
                        Button {
                            if BloomSignSourceAdapter.available && state == .saved { accountAction(signOut: false) }
                            else if BloomSignSourceAdapter.available && (state == .notLinked || state == .incomplete) { nativeLogin() }
                            else if onNext != nil && !BloomSignSourceAdapter.available {
                                launch(mode: state == .saved || state == .unknown ? "manage" : "signin")
                            } else { reload() }
                        } label: {
                            Label(!BloomSignSourceAdapter.available && onNext != nil
                                  ? t("Abrir cuenta en motor original", "Open account in original engine")
                                  : state == .unknown || !BloomSignSourceAdapter.available
                                  ? t("Comprobar cuenta", "Check account")
                                  : state == .saved ? t("Validar sesión con Apple", "Verify Apple session")
                                  : t("Iniciar sesión con Apple", "Sign in with Apple"), systemImage: "person.crop.circle")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent).tint(tint).disabled(busy || isPreview)
                        .accessibilityIdentifier("bloombox.account.signin")
                        // Preserve explicit setup recovery for the welcome wizard.
                        if onNext != nil && (state == .notLinked || state == .incomplete || state == .unknown) {
                            Button { launch(mode: "signin") } label: {
                                Label(t("Abrir login original y reparar conexión", "Open original login and repair connection"), systemImage: "arrow.clockwise")
                                    .font(.subheadline.weight(.medium))
                            }
                            .disabled(busy || isPreview)
                            .accessibilityIdentifier("bloombox.account.repair")
                        }
                        if BloomSignSourceAdapter.available && state == .saved {
                            if accountVerified { Label(t("Sesión validada con Apple", "Apple session verified"), systemImage: "checkmark.circle").foregroundStyle(.green) }
                            Button(t("Cerrar sesión", "Sign out"), role: .destructive) { signOutConfirm = true }.disabled(busy || isPreview)
                        }
                        if busy && !prompting {
                            ProgressView(onNext != nil
                                         ? (anisetteChoice == "automatic"
                                            ? t("Comprobando servidores Anisette e iniciando sesión…", "Checking Anisette servers and signing in…")
                                            : t("Comprobando el servidor Anisette e iniciando sesión…", "Checking the Anisette server and signing in…"))
                                         : t("Procesando cuenta…", "Processing account…"))
                        }
                        Text(t("BloomSign usa la autenticación original de Apple. Las credenciales y el código se envían al motor en memoria; no se escriben en archivos de intercambio. El login original permanece como recuperación.", "BloomSign uses the original Apple authentication flow. Credentials and codes are sent to the engine in memory, never written to exchange files. Original sign-in remains available for recovery."))
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button(t("Comprobar cuenta", "Check account")) { reload() }
                            .font(.footnote).disabled(busy || isPreview)
                    }
                    if let failure { Text(failure).font(.footnote).foregroundStyle(.orange) }
                    if let onNext {
                        Button {
                            if !isPreview, #available(iOS 26.0, *) {
                                _ = BloomBoxAppleAccount.importBundledJITLessCertificate()
                            }
                            onNext()
                        } label: {
                            Text(state == .saved || state == .unavailable ? t("Continuar", "Continue") : t("Configurar más tarde", "Set up later"))
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
                        }.buttonStyle(.bordered).disabled(busy)
                        .accessibilityIdentifier("bloombox.wizard.account.continue")
                    }
                    if let onBack { Button(t("Atrás", "Back"), action: onBack).disabled(busy) }
                }.padding(25)
                }
            }
        }
        .onAppear { refreshAccountScreen() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { refreshAccountScreen() }
        }
        .alert(t("Otra cuenta Apple", "Another Apple account"), isPresented: $otherAccountInfo) {
            Button(t("Entendido", "OK"), role: .cancel) {}
        } message: {
            Text(t("El motor solo admite una sesión activa. Para usar otra cuenta debes cerrar sesión e iniciar con la nueva. Las apps existentes pueden necesitar su cuenta de firma original. No se cambiará nada automáticamente.", "The engine supports one active session. To use another account, sign out and sign in with the new one. Existing apps may need their original signing account. Nothing is changed automatically."))
        }
        .alert(t("¿Cerrar sesión?", "Sign out?"), isPresented: $signOutConfirm) {
            Button(t("Cerrar sesión", "Sign out"), role: .destructive) { accountAction(signOut: true) }
            Button(t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(t("Se eliminará la sesión guardada del motor. Se conservarán los certificados; necesitarás volver a iniciar sesión para firmar.", "The engine's saved session will be removed. Certificates are kept; sign in again to sign apps."))
        }
        .alert(t("¿Reset adi.pb?", "Reset adi.pb?"), isPresented: $resetAdiConfirm) {
            Button(t("Reset adi.pb", "Reset adi.pb"), role: .destructive) { resetWizardAdi() }
            Button(t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(t("Se restablecerá solo la identidad Anisette. Los encabezados, certificados, pairing y credenciales se conservan.", "Only the Anisette identity will be reset. Headers, certificates, pairing data and credentials are kept."))
        }
        .alert(t("adi.pb restablecido", "adi.pb reset"), isPresented: $resetAdiDone) {
            Button(t("Entendido", "OK"), role: .cancel) {}
        } message: {
            Text(t("La identidad Anisette se restableció. Ya puedes iniciar sesión.", "The Anisette identity was reset. You can sign in now."))
        }
    }

    private var wizardAnisetteControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t("USA SOLO CUENTAS SECUNDARIAS NO TU CUENTA PRINCIPAL",
                   "USE ONLY SECONDARY ACCOUNTS, NOT YOUR PRIMARY ACCOUNT"))
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .padding(.horizontal, 10)
                .background(Color.red.opacity(0.88), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityIdentifier("bloombox.wizard.account.secondary-warning")
            Menu {
                Button {
                    chooseWizardAnisette("automatic")
                } label: {
                    if anisetteChoice == "automatic" {
                        Label(t("Automático", "Automatic"), systemImage: "checkmark")
                    } else {
                        Text(t("Automático", "Automatic"))
                    }
                }
                ForEach(trustedAnisetteServers, id: \.self) { address in
                    Button {
                        chooseWizardAnisette(address)
                    } label: {
                        if anisetteChoice == address {
                            Label(wizardAnisetteLabel(address), systemImage: "checkmark")
                        } else {
                            Text(wizardAnisetteLabel(address))
                        }
                    }
                }
            } label: {
                HStack {
                    Label(t("Servidor Anisette", "Anisette server"), systemImage: "server.rack")
                    Spacer()
                    Text(wizardAnisetteLabel(anisetteChoice))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
                .font(.subheadline.weight(.medium))
            }
            .disabled(busy || isPreview || !BloomSignSourceAdapter.available)
            .accessibilityIdentifier("bloombox.wizard.account.anisette-menu")
            Text(anisetteChoice == "automatic"
                 ? t("Automático valida los servidores de confianza y elige uno que responda antes de iniciar sesión.",
                     "Automatic checks trusted servers and picks one that responds before sign-in.")
                 : t("Se usará solo este servidor. Si falla, no se cambiará a otro automáticamente.",
                     "Only this server will be used. If it fails, login will not switch to another one."))
                .font(.caption).foregroundStyle(.secondary)
            Button {
                resetAdiConfirm = true
            } label: {
                Label(t("Reset adi.pb", "Reset adi.pb"), systemImage: "arrow.counterclockwise")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(busy || isPreview || !BloomSignSourceAdapter.available)
            .accessibilityIdentifier("bloombox.wizard.account.reset-adi")
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private func wizardAnisetteLabel(_ value: String) -> String {
        if value == "automatic" { return t("Automático", "Automatic") }
        return URL(string: value)?.host ?? value
    }

    // Settings dashboard: same ambient background and profile identity as BloomBox.
    private var accountDashboard: some View {
        VStack(spacing: 15) {
            VStack(spacing: 6) {
                Label(t("Cuenta Apple", "Apple Account"), systemImage: "apple.logo")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text(t("Tu cuenta, dispositivos y firma de apps.", "Your account, devices and app signing."))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.padding(.vertical, 8)
            accountCard {
                HStack(alignment: .center, spacing: 13) {
                    BloomBoxProfileAvatar(profile: profile ?? .initial, size: 76)
                    VStack(alignment: .leading, spacing: 6) {
                        if accountInfo != nil || state == .saved {
                            Label(t("Cuenta principal", "Primary account"), systemImage: "star.fill")
                                .font(.caption.weight(.semibold)).foregroundStyle(tint)
                        }
                        Text(accountInfo?.name.isEmpty == false ? (accountInfo?.name ?? "") : (profile?.name ?? t("Cuenta Apple", "Apple Account")))
                            .font(.title2.bold()).lineLimit(2)
                        if let info = accountInfo {
                            Text(info.maskedEmail).font(.subheadline).foregroundStyle(.secondary)
                                .lineLimit(1).minimumScaleFactor(0.65)
                        } else {
                            Text(state == .notLinked ? t("Sin cuenta vinculada", "No linked account") : t("Datos Apple no disponibles", "Apple details unavailable"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Label(accountVerified ? t("Sesión validada", "Session verified") : headline,
                              systemImage: accountVerified ? "checkmark.circle.fill" : "info.circle")
                            .font(.caption.weight(.semibold)).foregroundStyle(accountVerified ? Color.green : tint)
                    }
                    Spacer(minLength: 0)
                }
            }

            HStack(alignment: .top, spacing: 8) {
                accountButton(state == .notLinked ? t("Añadir cuenta", "Add account") : t("Otra cuenta", "Another account"), "person.badge.plus", color: tint) {
                    if state == .notLinked || state == .incomplete && accountInfo == nil { nativeLogin() }
                    else { otherAccountInfo = true }
                }.disabled(busy || !BloomSignSourceAdapter.available)
                accountButton(t("Validar sesión", "Verify session"), "checkmark.shield", color: tint) {
                    accountAction(signOut: false)
                }.disabled(busy || !BloomSignSourceAdapter.available || state == .notLinked || state == .unavailable)
                accountButton(t("Cerrar sesión", "Sign out"), "rectangle.portrait.and.arrow.right", color: .red) {
                    signOutConfirm = true
                }.disabled(busy || !BloomSignSourceAdapter.available || state == .notLinked || state == .unavailable)
            }
            if busy { ProgressView(t("Consultando BloomSign…", "Checking BloomSign…")).font(.footnote) }
            if let failure { Label(failure, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }

            accountCard {
                Label(t("Información de la cuenta", "Account information"), systemImage: "info.circle.fill")
                    .font(.headline).foregroundStyle(tint)
                accountRow(t("Tipo de cuenta", "Account type"), teamTypeText, "person.crop.circle.badge.checkmark")
                Divider()
                accountRow(t("Equipo de desarrollo", "Developer team"), accountInfo?.teamName ?? "—", "person.2")
                Divider()
                accountRow("Team ID", accountInfo?.teamID ?? "—", "number")
                Divider()
                accountRow(t("App IDs registrados", "Registered App IDs"), accountInfo?.appIDCount.map { String($0) } ?? "—", "square.stack")
                Divider()
                accountRow(t("Última validación", "Last verification"), accountInfo?.validatedAt?.formatted(date: .abbreviated, time: .shortened) ?? t("Sin validar", "Not verified"), "clock")
            }

            accountCard {
                Label(t("Dispositivos de desarrollo", "Development devices"), systemImage: "iphone")
                    .font(.headline).foregroundStyle(tint)
                if let devices = accountInfo?.devices {
                    if devices.isEmpty {
                        Text(t("Sin dispositivos registrados.", "No registered devices.")).font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(devices.prefix(showDevices ? 500 : 3).enumerated()), id: \.offset) { row in
                            Label(row.element, systemImage: "iphone.gen3")
                                .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 5)
                        }
                        if devices.count > 3 {
                            Button(showDevices ? t("Ver menos", "Show less") : t("Ver todos", "Show all") + " (\(devices.count))") { showDevices.toggle() }
                                .font(.footnote.weight(.semibold))
                        }
                    }
                } else {
                    Text(t("Valida la sesión para consultar los dispositivos registrados en el equipo de desarrollo.", "Verify your session to query registered developer-team devices."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Text(t("No es la lista de dispositivos vinculados a iCloud.", "This is not the iCloud device list.")).font(.caption2).foregroundStyle(.secondary)
            }

            accountCard {
                HStack {
                    Label("BloomSign", systemImage: "shield.lefthalf.filled").font(.headline).foregroundStyle(tint)
                    Spacer()
                    Text(BloomSignSourceAdapter.available ? t("Incluido", "Bundled") : t("No disponible", "Unavailable"))
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 6) {
                    accountMetric(t("Apps activas", "Active apps"), signerSnapshot?.publishedApps.map { String($0.count) } ?? "—", "app.badge")
                    Divider()
                    accountMetric(t("Certificados locales", "Local certificates"), accountInfo.map { String($0.localCertificates) } ?? "—", "checkmark.seal")
                    Divider()
                    accountMetric(t("Vence primero", "Next expiration"), signerSnapshot?.publishedApps?.nearestExpiration?.formatted(date: .abbreviated, time: .omitted) ?? "—", "calendar")
                }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 7)
                if let count = accountInfo?.remoteCertificates {
                    accountRow(t("Certificados del equipo", "Team certificates"), String(count), "checkmark.seal")
                }
                Text(t("Apps y fechas del registro general del motor; no son una comprobación en tiempo real.", "Apps and dates from the engine's overall snapshot, not a live verification."))
                    .font(.caption2).foregroundStyle(.secondary)
                Divider()
                NavigationLink {
                    Form {
                        Section {
                            NavigationLink {
                                BloomSignManagementView(certificates: true)
                            } label: { Label(t("Certificados locales", "Local certificates"), systemImage: "key") }
                            NavigationLink {
                                BloomSignManagementView(certificates: false)
                            } label: { Label(t("Servidor Anisette", "Anisette server"), systemImage: "server.rack") }
                            NavigationLink {
                                BloomSignNativePreferencesView(keys: [.localVPN], heading: t("Conexión de firma", "Signing connection"), showPairing: true)
                            } label: { Label(t("Pairing y conexión", "Pairing and connection"), systemImage: "link") }
                        }
                    }.navigationTitle(t("Ajustes de firma", "Signing settings"))
                } label: {
                    HStack {
                        Label(t("Ajustes de firma", "Signing settings"), systemImage: "gearshape")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.font(.subheadline.weight(.medium))
                }.buttonStyle(.plain).disabled(busy)
            }

            accountCard {
                Label(t("Otras cuentas", "Other accounts"), systemImage: "person.2.fill")
                    .font(.headline).foregroundStyle(tint)
                Text(t("Una sesión activa por ahora. Las cuentas independientes necesitan soporte adicional del motor.", "One active session for now. Independent accounts require additional engine support."))
                    .font(.footnote).foregroundStyle(.secondary)
                Button { if state == .notLinked { nativeLogin() } else { otherAccountInfo = true } } label: {
                    Label(t("Añadir otra cuenta", "Add another account"), systemImage: "plus.circle")
                        .font(.subheadline.weight(.medium))
                }.disabled(busy || !BloomSignSourceAdapter.available)
            }
            Button(t("Volver a consultar los datos", "Reload account details")) {
                refreshAccountScreen()
            }.font(.footnote).disabled(busy)
        }
        .tint(tint)
        .accessibilityIdentifier("bloombox.account.dashboard")
    }

    private var teamTypeText: String {
        switch accountInfo?.teamType {
        case "free": return t("Desarrollo gratuito", "Free developer")
        case "individual": return t("Developer individual", "Individual developer")
        case "organization": return t("Organización", "Organization")
        default: return "—"
        }
    }

    private func accountCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.10), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .allowsHitTesting(false)
            }
            .overlay { RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(tint.opacity(0.22), lineWidth: 1).allowsHitTesting(false) }
    }

    private func accountButton(_ label: String, _ icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3.weight(.semibold))
                Text(label).font(.caption.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity, minHeight: 54)
                .padding(.vertical, 4)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 15))
                .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(color.opacity(0.38), lineWidth: 1) }
                .foregroundStyle(color)
        }.buttonStyle(.plain)
    }

    private func accountRow(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 23)
            Text(title).font(.subheadline)
            Spacer(minLength: 8)
            Text(value).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing).textSelection(.disabled)
        }
    }

    private func accountMetric(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(title).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text(value).font(.subheadline.bold()).multilineTextAlignment(.center).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity)
    }

    @MainActor private func refreshAccountScreen() {
        reload()
        guard onNext == nil, !isPreview, !busy else { return }
        accountVerified = false
        accountInfo = nil
        guard BloomSignSourceAdapter.available, state != .notLinked, state != .unavailable else { return }
        busy = true
        failure = nil
        Task { @MainActor in
            defer { busy = false; reload() }
            do { accountInfo = try await BloomSignSourceAdapter.accountProfile(verify: false) }
            catch { failure = t("No se pudieron consultar los datos de la cuenta. Valida la sesión o revisa la conexión.", "Account details unavailable. Verify the session or check the connection.") }
        }
    }

    @MainActor private func nativeLogin() {
        guard !busy, !isPreview else { return }
        busy = true
        prompting = false
        failure = nil
        accountVerified = false
        Task { @MainActor in
            let watch = Task { @MainActor in
                while !Task.isCancelled {
                    prompting = Self.loginAlertPresented
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
            }
            defer {
                watch.cancel()
                prompting = false
                busy = false
                reload()
            }
            do {
                try await BloomSignSourceAdapter.login()
                if #available(iOS 26.0, *) {
                    _ = BloomBoxAppleAccount.importBundledJITLessCertificate()
                }
                if onNext == nil {
                    accountInfo = try? await BloomSignSourceAdapter.accountProfile(verify: false)
                    accountVerified = false
                } else { accountVerified = true }
            } catch {
                busy = false
                prompting = Self.loginAlertPresented
                let result = error as NSError
                if result.domain == "BloomSignSource" && ["login-cancelled", "login-reported"].contains(result.localizedDescription) {
                    return // Keep the stage-specific prompt. Cancellation is not a failed login.
                }
                failure = BloomBoxL10n.homePhraseUI(
                    "Revisa la sesión y el estado de firma antes de volver a iniciar sesión.",
                    "Check session and signing status before signing in again.",
                    "Confira a sessão e a assinatura antes de iniciar a sessão novamente.")
            }
        }
    }

    @MainActor private static var loginAlertPresented: Bool {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                var presenter = window.rootViewController
                while let next = presenter?.presentedViewController { presenter = next }
                if presenter is UIAlertController { return true }
            }
        }
        return false
    }

    @MainActor private func accountAction(signOut: Bool) {
        guard !busy, !isPreview else { return }
        busy = true
        failure = nil
        accountVerified = false
        Task { @MainActor in
            defer { busy = false; reload() }
            do {
                if signOut {
                    accountInfo = nil
                    try await BloomSignSourceAdapter.signOut()
                } else if onNext == nil {
                    accountInfo = nil
                    accountInfo = try await BloomSignSourceAdapter.accountProfile(verify: true)
                    accountVerified = accountInfo?.validatedAt != nil
                } else { try await BloomSignSourceAdapter.checkAccount(); accountVerified = true }
            } catch { failure = t("No se confirmó la operación. Revisa la conexión y la cuenta.", "Operation not confirmed. Check connection and account.") }
        }
    }

    private func signerStatus(_ snapshot: BloomSignSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("BloomSign", systemImage: "shield.lefthalf.filled")
                .font(.headline).foregroundStyle(tint)
            Text(snapshot.account == .unavailable
                 ? t("Motor de firma no incluido", "Signing engine not included")
                 : t("Motor de firma incluido", "Bundled signing engine"))
                .font(.subheadline.weight(.medium))
            if let version = snapshot.engineVersion {
                Text(t("Motor", "Engine") + " · " + version)
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            if let apps = snapshot.publishedApps {
                Divider()
                HStack {
                    Text(t("Apps activas registradas", "Recorded active apps"))
                    Spacer()
                    Text(String(apps.count)).monospacedDigit()
                }.font(.subheadline)
                if let expiration = apps.nearestExpiration {
                    Text(t("Próximo vencimiento registrado", "Earliest recorded expiration"))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(expiration, style: .date).font(.subheadline.weight(.medium))
                }
                HStack {
                    Text(t("Último registro", "Last snapshot"))
                    Spacer()
                    Text(apps.publishedAt, style: .relative)
                }.font(.caption).foregroundStyle(.secondary)
                Text(t("Datos publicados por el motor de firma; no son una comprobación en tiempo real.", "Data published by the signing engine; not a live verification."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(t("Todavía no hay un registro de aplicaciones disponible.", "No app snapshot is available yet."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityIdentifier("bloombox.bloomsign.status")
    }

    @MainActor private func chooseWizardAnisette(_ value: String) {
        guard onNext != nil, !busy, !isPreview, BloomSignSourceAdapter.available else { return }
        guard value == "automatic" || trustedAnisetteServers.contains(value) else { return }
        busy = true
        failure = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                _ = try await BloomSignSourceAdapter.manage(action: "anisette-choice", target: value)
                anisetteChoice = value
            } catch {
                anisetteChoice = BloomBoxJITPairingStorage().bloomSignAnisetteChoice()
                failure = t("No se pudo guardar el servidor Anisette. Inténtalo de nuevo.",
                            "Could not save the Anisette server. Try again.")
            }
        }
    }

    @MainActor private func resetWizardAdi() {
        guard onNext != nil, !busy, !isPreview, BloomSignSourceAdapter.available else { return }
        busy = true
        failure = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                _ = try await BloomSignSourceAdapter.manage(action: "anisette-reset")
                resetAdiDone = true
            } catch {
                failure = t("No se pudo restablecer adi.pb. Inténtalo de nuevo.",
                            "Could not reset adi.pb. Try again.")
            }
        }
    }

    @MainActor private func reload() {
        if onNext != nil, !busy {
            anisetteChoice = isPreview ? "automatic" : BloomBoxJITPairingStorage().bloomSignAnisetteChoice()
        }
        guard !isPreview else { state = .notLinked; signerSnapshot = nil; return }
        if onNext == nil {
            let snapshot = BloomSignEmbeddedStatusAdapter().snapshot()
            signerSnapshot = snapshot
            switch snapshot.account {
            case .unavailable: state = .unavailable
            case .notLinked: state = .notLinked
            case .incomplete: state = .incomplete
            case .saved: state = .saved
            case .unknown: state = .unknown
            }
        } else {
            state = BloomBoxAppleAccount.state()
        }
    }
    @MainActor private func launch(mode: String) {
        guard !busy, !isPreview else { return }
        busy = true
        failure = nil
        Task { @MainActor in
            defer { busy = false; reload() }
            do { try await BloomBoxAppleAccount.open(mode: mode) }
            catch { failure = t("No se pudo abrir SideStore. Reintenta desde Ajustes.", "Could not open SideStore. Retry from Settings.") }
        }
    }
}


/// Read-only native library; the signing engine remains the owner of mutations.
struct BloomSignNativeAppsView: View {
    let showAdvancedActions: Bool
    let dashboard: Bool
    let guestContent: AnyView?
    let accentHex: String
    let hostRenewalOnly: Bool
    init(showAdvancedActions: Bool = false, dashboard: Bool = false, guestContent: AnyView? = nil, accentHex: String = "8A6CF4", hostRenewalOnly: Bool = false) {
        self.showAdvancedActions = showAdvancedActions
        self.dashboard = dashboard
        self.guestContent = guestContent
        self.accentHex = accentHex
        self.hostRenewalOnly = hostRenewalOnly
    }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot: BloomSignSnapshot?
    @State private var busy = false
    @State private var failed = false
    @State private var actionApp: BloomSignPublishedApp?
    @State private var action: BloomSignAppAction = .refresh
    @State private var confirmAction = false
    @State private var prompt: BloomSignInstallPrompt?
    @State private var promptWindow: BloomBoxPromptWindow?
    @State private var progress = 0.0
    @State private var done = false
    @State private var confirmAll = false
    @State private var batchReceipt: BloomSignRenewalReceipt?
    @State private var batchStarted = false
    @State private var individualResult: String?
    @State private var teamType: String?
    @State private var iconCache: [String: UIImage] = [:]
    @AppStorage(BloomBoxAutomaticPolicy.renewalKey) private var automaticHostRenewal = true
    @ObservedObject private var autoRenewal = BloomBoxAutoRenewal.shared
    private var english: Bool { BloomBoxL10n.isEnglish }
    private func label(_ action: BloomSignAppAction) -> String {
        switch action {
        case .refresh: return english ? "Refresh" : "Renovar"
        case .activate: return english ? "Activate" : "Activar"
        case .deactivate: return english ? "Deactivate" : "Desactivar"
        case .backup: return english ? "Back up" : "Respaldar"
        case .restore: return english ? "Restore" : "Restaurar"
        case .delete: return english ? "Delete app" : "Eliminar app"
        }
    }

    @ViewBuilder private var hostRenewalHeader: some View {
                bloomSignPanel(glass: true, accentHex: accentHex) {
                    Label(BloomBoxHostRenewalReminder.text(
                        "Activa tu VPN y renueva BloomBox antes de que caduque.",
                        "Enable your VPN and refresh BloomBox before it expires.",
                        "Ative sua VPN e renove o BloomBox antes que expire."),
                        systemImage: "bell.badge")
                    if let data = snapshot?.publishedApps,
                       let host = BloomBoxHostRenewalReminderPolicy.host(in: data, currentBundle: Bundle.main.bundleIdentifier) {
                        Text(host.name).font(.headline)
                        Text(host.expiration, style: .date).font(.caption).foregroundStyle(.secondary)
                        Button {
                            action = .refresh
                            actionApp = host
                            confirmAction = true
                        } label: {
                            Label(BloomBoxHostRenewalReminder.text("Renovar BloomBox", "Renew BloomBox", "Renovar o BloomBox"),
                                  systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || autoRenewal.running || BloomSignSourceAdapter.operationInProgress ||
                                  !BloomSignSourceAdapter.available || !BloomSignAppAction.permits(host.id, action: .refresh))
                    } else {
                        Text(BloomBoxHostRenewalReminder.text("No se encontró la firma de BloomBox. Actualiza la lista.",
                            "BloomBox signing record not found. Update the list.",
                            "Registro de assinatura do BloomBox não encontrado. Atualize a lista."))
                            .foregroundStyle(.secondary)
                    }
                    Button(BloomBoxHostRenewalReminder.text("Actualizar lista", "Update app list", "Atualizar lista")) { updateInventory() }
                        .disabled(busy || autoRenewal.running || !BloomSignSourceAdapter.available)
                }
    }

    @ViewBuilder private var appSections: some View {
            if hostRenewalOnly {
                hostRenewalHeader
            } else {
            if !dashboard {
            bloomSignPanel(glass: dashboard, accentHex: accentHex) {
                if let data = snapshot?.publishedApps {
                    HStack {
                        Text(english ? "Recorded active apps" : "Apps activas registradas")
                        Spacer()
                        Text(String(data.count)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(english ? "Last snapshot" : "Último registro")
                        Spacer()
                        Text(data.publishedAt, style: .relative).foregroundStyle(.secondary)
                    }
                    if data.apps.isEmpty {
                        Text(english ? "No recorded apps" : "No hay apps registradas")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(english ? "App data unavailable" : "Registro de apps no disponible")
                        .foregroundStyle(.secondary)
                }
            } header: { EmptyView() } footer: {
                Text(english ? "Published signing data, not a live iOS inventory or verified free slots." : "Datos publicados por el motor; no son un inventario en tiempo real ni espacios libres verificados.")
            }
            }
            if let data = snapshot?.publishedApps {
                bloomSignPanel(glass: dashboard, accentHex: accentHex) {
                    let active = data.apps.filter { $0.isActive }
                    ForEach(active) { app in
                        if dashboard && app.id != active.first?.id { Divider() }
                        appRow(app)
                    }
                    if dashboard && !active.isEmpty {
                        Text(autoRenewalHint).font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    HStack {
                        Text(dashboard ? (english ? "On iOS" : "En iOS") : (english ? "Active" : "Activas"))
                        Spacer()
                        Text(teamType == "free" ? String(data.count) + " / 3" : String(data.count) + (english ? " active" : " activas"))
                    }.font(.subheadline.weight(.semibold))
                }
                if data.includesInactiveApps && data.apps.contains(where: { !$0.isActive }) {
                    bloomSignPanel(glass: dashboard, accentHex: accentHex) {
                        let inactive = data.apps.filter { !$0.isActive }
                        ForEach(inactive) { app in
                            if dashboard && app.id != inactive.first?.id { Divider() }
                            appRow(app)
                        }
                    } header: { Text(english ? "Inactive" : "Inactivas") }
                }
            }
            if dashboard && snapshot?.publishedApps == nil {
                bloomSignPanel(glass: dashboard, accentHex: accentHex) {
                    Text(english ? "No signing record yet. Update the list." : "Aún no hay registro de firma. Actualiza la lista.").foregroundStyle(.secondary)
                } header: { Text(english ? "On iOS" : "En iOS") }
            }
            }
            bloomSignPanel(glass: dashboard, accentHex: accentHex) {
                Group {
                if dashboard && !hostRenewalOnly {
                    Button { confirmAll = true } label: {
                        Label(english ? "Refresh all applications" : "Renovar todas las aplicaciones", systemImage: "arrow.clockwise")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
                    }.buttonStyle(.borderedProminent)
                        .disabled(busy || autoRenewal.running || !BloomSignSourceAdapter.available || (snapshot?.publishedApps?.count ?? 0) == 0)
                }
                if busy { ProgressView(value: progress) }
                if let batchReceipt, batchStarted && !busy {
                    let result = batchReceipt.result(snapshot: snapshot?.publishedApps)
                    Text(result == .verified ? (english ? "All new dates verified" : "Todas las fechas nuevas comprobadas") :
                         (english ? "Check the renewed dates" : "Revisa las fechas renovadas"))
                        .font(.caption).foregroundStyle(result == .verified ? Color.green : Color.orange)
                }
                if let prompt {
                    Text(english ? prompt.titleEN : prompt.titleES).font(.headline)
                    ForEach(Array(prompt.details.enumerated()), id: \.offset) { row in Text(row.element).font(.caption.monospaced()) }
                    ForEach(prompt.choices.filter { $0 != "custom-icon" }, id: \.self) { choice in
                        Button(choiceLabel(choice), role: choice == "cancel" ? .destructive : nil) { reply(prompt, choice) }
                    }
                }
                if let individualResult { Text(individualResult).font(.caption).foregroundStyle(done ? Color.green : Color.orange) }
                else if done { Text(english ? "Engine confirmed operation." : "El motor confirmó la operación.").foregroundStyle(.green) }
                if failed { Text(english ? "Operation not confirmed. Check app state before retrying." : "Operación no confirmada. Revisa el estado de la app antes de reintentar.").foregroundStyle(.orange) }
                if dashboard { Divider() }
                if !hostRenewalOnly {
                    Button(english ? "Update app list" : "Actualizar lista") { updateInventory() }
                        .disabled(busy || !BloomSignSourceAdapter.available)
                }
                if !BloomSignSourceAdapter.available {
                    Text(english ? "Source engine unavailable." : "Motor desde fuente no disponible.").foregroundStyle(.secondary)
                }
                }
            }
            if dashboard && !hostRenewalOnly {
                bloomSignPanel(glass: dashboard, accentHex: accentHex) {
                    NavigationLink {
                        BloomSignNativePreferencesView(keys: [.autoLaunch, .backgroundRefresh, .cellularRefresh],
                            heading: english ? "Installation preferences" : "Preferencias de instalación", showAutomation: true, accentHex: accentHex)
                    } label: {
                        HStack {
                            Label(english ? "Installation preferences" : "Preferencias de instalación", systemImage: "slider.horizontal.3")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }.foregroundStyle(.primary).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if let guestContent { guestContent }
            }
    }

    var body: some View {
        Group {
            if dashboard {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) { appSections }
                        .padding(16)
                }
            } else {
                List { appSections }
            }
        }
        .tint(BloomBoxWizardPalette.color(accentHex))
        .navigationTitle(hostRenewalOnly ? BloomBoxHostRenewalReminder.text("Renovar BloomBox", "Renew BloomBox", "Renovar o BloomBox") : (dashboard ? (english ? "Applications" : "Aplicaciones") : (english ? "Native apps" : "Apps nativas")))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .interactiveDismissDisabled(hostRenewalOnly && (busy || autoRenewal.running))
        .toolbar {
            if hostRenewalOnly {
                ToolbarItem(placement: .confirmationAction) {
                    Button(BloomBoxHostRenewalReminder.text("Listo", "Done", "Concluído")) { dismiss() }
                        .disabled(busy || autoRenewal.running)
                }
            }
        }
        .alert(label(action) + " · " + (actionApp?.name ?? ""), isPresented: $confirmAction) {
            Button(label(action), role: action.destructive ? .destructive : nil) { executeAction() }
            Button(english ? "Cancel" : "Cancelar", role: .cancel) {}
        } message: {
            Text(english ? "The engine will perform this operation. Deactivation, restore and deletion may change installed app data. Confirm only if you intend this." : "El motor ejecutará esta operación. Desactivar, restaurar o eliminar puede cambiar los datos de la app instalada. Confirma solo si deseas hacerlo.")
        }
        .alert(english ? "Refresh all?" : "¿Renovar todas?", isPresented: $confirmAll) {
            Button(english ? "Refresh" : "Renovar") { renewAll() }
            Button(english ? "Cancel" : "Cancelar", role: .cancel) {}
        } message: {
            Text(english ? "Keep the signing VPN connected. BloomBox may restart." : "Mantén conectada la VPN de firma. BloomBox puede reiniciarse.")
        }
        .onAppear { reload() }
        .task {
            guard dashboard, BloomSignSourceAdapter.available, !autoRenewal.running, !BloomSignSourceAdapter.operationInProgress,
                  snapshot?.account == .saved else { return }
            teamType = (try? await BloomSignSourceAdapter.accountProfile(verify: false))?.teamType
        }
        .onChange(of: scenePhase) { phase in if phase == .active { reload() } }
        .onChange(of: autoRenewal.running) { value in if !value { reload() } }
    }

    @MainActor private func reload() {
        snapshot = BloomSignEmbeddedStatusAdapter().snapshot()
        if snapshot?.account != .saved { teamType = nil }
        iconCache = Dictionary(uniqueKeysWithValues: (snapshot?.publishedApps?.apps ?? []).prefix(150).compactMap { app in
            BloomSignEmbeddedStatusAdapter.publishedIcon(app.id).map { (app.id, $0) }
        })
    }

    @MainActor private func renewAll() {
        guard !busy, !autoRenewal.running else { return }
        busy = true; failed = false; done = false; progress = 0; individualResult = nil
        actionApp = nil
        batchReceipt = snapshot?.publishedApps.flatMap { BloomSignRenewalReceipt(snapshot: $0) }
        batchStarted = true
        Task { @MainActor in
            defer { busy = false; reload() }
            do {
                try await BloomSignRenewalAdapter.renewDirectly { value in
                    Task { @MainActor in progress = min(0.99, max(0, value)) }
                }
                progress = 1
                await BloomBoxUpdater.shared.syncSigningAlerts()
            } catch { failed = true }
        }
    }

    @MainActor private func updateInventory() {
        guard !busy, !autoRenewal.running else { return }
        busy = true
        failed = false
        done = false
        individualResult = nil
        progress = 0
        Task { @MainActor in
            defer { busy = false; reload() }
            do {
                try await BloomSignSourceAdapter.refreshPublishedApps()
                await BloomBoxHostRenewalReminder.shared.synchronize()
            } catch { failed = true }
        }
    }

    private func choiceLabel(_ choice: String) -> String {
        BloomSignInstallPrompt.choiceLabel(choice, english: english)
    }
    @MainActor private func reply(_ value: BloomSignInstallPrompt, _ choice: String) {
        guard busy, prompt == value, promptWindow?.allows(value.requestID, value.id) == true else { return }
        do { try BloomSignSourceAdapter.answer(value, choice: choice); promptWindow?.finish(); prompt = nil }
        catch { failed = true }
    }
    @MainActor private func executeAction() {
        guard !busy, !autoRenewal.running, let app = actionApp else { return }
        if hostRenewalOnly {
            guard action == .refresh, !BloomSignSourceAdapter.operationInProgress,
                  let data = BloomSignEmbeddedStatusAdapter.readPublishedApps(),
                  let host = BloomBoxHostRenewalReminderPolicy.host(in: data, currentBundle: Bundle.main.bundleIdentifier),
                  host.id == app.id, host.expiration == app.expiration else {
                reload()
                individualResult = BloomBoxHostRenewalReminder.text(
                    "La firma cambió; revisa la fecha antes de volver a renovar.",
                    "The signing record changed. Check the date before trying again.",
                    "O registro de assinatura mudou. Confira a data antes de tentar novamente.")
                done = false
                return
            }
        }
        busy = true
        failed = false
        done = false
        individualResult = nil
        batchStarted = false
        progress = 0
        let id = UUID()
        promptWindow = BloomBoxPromptWindow(request: id)
        let selected = action
        Task { @MainActor in
            let poll = Task { @MainActor in
                while !Task.isCancelled {
                    if let current = BloomSignSourceAdapter.installPrompt(id: id), promptWindow?.observe(current.requestID, current.id) == true { prompt = current } else { prompt = nil }
                    do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
                }
            }
            defer { poll.cancel(); promptWindow = nil; prompt = nil; busy = false; reload() }
            do {
                if selected == .refresh {
                    try await BloomSignVPNRecovery.renewApp(
                        id: id, bundle: app.id, expiration: app.expiration,
                        progress: { value in Task { @MainActor in progress = value } }
                    )
                } else {
                    _ = try await BloomSignSourceAdapter.manage(
                        id: id, action: selected.rawValue, target: app.id
                    ) { value in
                        Task { @MainActor in progress = value }
                    }
                }
                if selected == .refresh {
                    let refreshed = BloomSignEmbeddedStatusAdapter.readPublishedApps()?.apps.first(where: { $0.id == app.id })
                    done = refreshed.map { $0.expiration > app.expiration } == true
                    individualResult = done
                        ? (english ? "New expiration verified" : "Nueva fecha de caducidad comprobada")
                        : (english ? "New expiration not confirmed" : "No se confirmó una fecha nueva")
                    await BloomBoxUpdater.shared.syncSigningAlerts()
                } else { done = true }
            } catch { failed = true }
        }
    }

    private var autoRenewalLabel: String {
        BloomBoxL10n.isBrazilianPortuguese ? "Renovação automática" :
            (english ? "Automatic renewal" : "Renovación automática")
    }

    private var autoRenewalHint: String {
        BloomBoxL10n.isBrazilianPortuguese ? "Renova ao abrir o BloomBox se faltarem três dias ou menos." :
            (english ? "Renews when BloomBox opens if three days or less remain." :
                "Renueva al abrir BloomBox si quedan tres días o menos.")
    }

    private func appRow(_ app: BloomSignPublishedApp) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Group {
                    if let icon = iconCache[app.id] {
                        Image(uiImage: icon).resizable().scaledToFit()
                    } else {
                        Image(systemName: "app.fill").font(.title2).foregroundStyle(.tint)
                    }
                }.frame(width: 46, height: 46).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 11))
                    .clipShape(RoundedRectangle(cornerRadius: 11)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.name).font(.body.weight(.medium))
                    if !dashboard { Text(app.id).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    if app.isActive {
                        let days = Int(min(36500, max(0, ceil(app.expiration.timeIntervalSinceNow / 86400))))
                        let health = BloomSignExpiryHealth.classify(app.expiration)
                        Text(health == .expired ? (english ? "Expired" : "Vencida") :
                            String(days) + (english ? " days remaining" : " días restantes"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(health == .expired ? Color.red : (health == .healthy ? Color.green : Color.orange))
                        Text(app.expiration, style: .date).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if dashboard && busy && actionApp?.id == app.id {
                    ProgressView().frame(width: 38, height: 38)
                } else if dashboard && app.isActive && BloomSignAppAction.permits(app.id, action: .refresh) && BloomSignSourceAdapter.available {
                    Button {
                        action = .refresh; actionApp = app; executeAction()
                    } label: {
                        Image(systemName: "arrow.clockwise").font(.headline)
                            .frame(width: 38, height: 38)
                            .background(.thinMaterial, in: Circle())
                    }.buttonStyle(.borderless).disabled(busy || autoRenewal.running)
                        .accessibilityLabel(english ? "Refresh " + app.name : "Renovar " + app.name)
                }
                if BloomSignAppAction.permits(app.id), BloomSignSourceAdapter.available && !dashboard {
                    Menu {
                        ForEach(BloomSignAppAction.allCases.filter { item in
                            let supported = app.isActive ? item != .activate : (item == .activate || item == .delete)
                            return supported && (showAdvancedActions || (item != .backup && item != .restore))
                        }) { item in
                            Button(label(item), role: item.destructive ? .destructive : nil) {
                                action = item
                                actionApp = app
                                confirmAction = true
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title2)
                    }.disabled(busy)
                }
            }
            if dashboard && app.isActive && BloomSignSourceAdapter.available,
               let data = snapshot?.publishedApps {
                let hostID = BloomBoxAutomaticPolicy.host(in: data, currentBundle: Bundle.main.bundleIdentifier)?.id
                if app.id == hostID || BloomBoxAutomaticPolicy.canAutomaticallyRenew(app, currentHostID: hostID) {
                    Toggle(isOn: app.id == hostID ? $automaticHostRenewal : Binding(
                        get: { autoRenewal.selectedApps.contains(app.id) },
                        set: { autoRenewal.setAutomaticRenewal($0, for: app) }
                    )) {
                        Text(autoRenewalLabel).font(.caption.weight(.medium))
                    }
                    .disabled(busy || autoRenewal.running || BloomSignSourceAdapter.operationInProgress)
                    .accessibilityLabel(autoRenewalLabel + " · " + app.name)
                    .accessibilityHint(autoRenewalHint)
                }
            }
        }
    }
}


/// Renewal uses the original signing pipeline and verifies published dates separately.
struct BloomSignRenewalView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var snapshot: BloomSignPublishedApps?
    @State private var receipt: BloomSignRenewalReceipt?
    @State private var busy = false
    @State private var checking = false
    @State private var confirm = false
    @State private var failure: String?
    @State private var progress = 0.0
    @State private var completed = false
    private var en: Bool { BloomBoxL10n.isEnglish }
    private func tr(_ es: String, _ english: String) -> String { BloomBoxL10n.pick(es, english, useEnglish: en) }
    private var activeApps: [BloomSignPublishedApp] { snapshot?.apps.filter { $0.isActive } ?? [] }
    private var verifiedIDs: Set<String> { receipt?.verifiedIDs(snapshot: snapshot) ?? [] }
    private var locked: Bool { busy || checking }

    private var resultText: String {
        guard let receipt else { return tr("Sin comprobación de fechas registrada.", "No recorded date verification.") }
        switch receipt.result(snapshot: snapshot) {
        case .verified: return tr("Todas las fechas registradas se extendieron.", "All tracked expiration dates were extended.")
        case .partial: return tr("Renovación parcialmente comprobada.", "Refresh partially verified.")
        case .waiting: return tr("Aún no se confirman fechas nuevas.", "New dates not yet confirmed.")
        case .unavailable: return tr("No se pudo consultar el registro.", "App snapshot unavailable.")
        case .expired: return tr("La comprobación anterior caducó.", "Previous verification expired.")
        }
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    Label("BloomSign", systemImage: "arrow.triangle.2.circlepath")
                        .font(.headline).foregroundStyle(.tint)
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("Apps activas", "Active apps")).font(.caption).foregroundStyle(.secondary)
                            Text(snapshot.map { String($0.count) } ?? "—").font(.largeTitle.bold()).monospacedDigit()
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(tr("Próximo vencimiento", "Next expiration")).font(.caption).foregroundStyle(.secondary)
                            if let expiry = snapshot?.nearestExpiration {
                                Text(expiry, style: .date).font(.headline)
                                Text(expiry, style: .relative).font(.caption).foregroundStyle(expiry <= Date() ? Color.red : Color.secondary)
                            } else { Text("—").font(.headline) }
                        }
                    }
                    if let snapshot {
                        Text(tr("Registro del motor", "Engine snapshot") + " · " + snapshot.publishedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text(tr("Actualiza la lista para consultar las apps.", "Update the list to see your apps.")).font(.caption).foregroundStyle(.secondary)
                    }
                    Button { confirm = true } label: {
                        Label(tr("Renovar todas", "Refresh all"), systemImage: "arrow.clockwise")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(locked || !BloomSignSourceAdapter.available)
                    Button { check() } label: {
                        Label(tr("Actualizar lista", "Update app list"), systemImage: "list.bullet")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(locked || !BloomSignSourceAdapter.available)
                }.padding(.vertical, 7)
            }

            if busy || checking || receipt != nil || completed || failure != nil {
                Section(tr("Estado", "Status")) {
                    if checking { ProgressView(tr("Consultando el motor…", "Checking the engine…")) }
                    if busy {
                        if progress > 0 {
                            ProgressView(value: min(progress, 0.99)) {
                                Text(progress >= 0.99 ? tr("Confirmando resultado…", "Confirming result…") : tr("Renovando firmas…", "Refreshing signatures…"))
                            }
                            Text("\(Int(min(progress, 0.99) * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        } else { ProgressView(tr("Iniciando motor…", "Starting engine…")) }
                        Text(tr("Mantén BloomBox abierto y la VPN configurada.", "Keep BloomBox open with VPN configured.")).font(.caption).foregroundStyle(.secondary)
                    }
                    if let receipt, !busy {
                        Label(resultText, systemImage: receipt.result(snapshot: snapshot) == .verified ? "checkmark.circle.fill" : "info.circle")
                            .foregroundStyle(receipt.result(snapshot: snapshot) == .verified ? Color.green : Color.secondary)
                        Text(tr("Fechas comprobadas", "Verified dates") + ": \(verifiedIDs.count)/\(receipt.baseline.count)").font(.subheadline.monospacedDigit())
                        ProgressView(value: Double(verifiedIDs.count), total: Double(max(1, receipt.baseline.count)))
                    }
                    if completed && !busy {
                        Text(tr("El motor terminó. Las fechas se comprueban por separado.", "Engine finished. Dates are verified separately.")).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let failure {
                        Label(errorText(failure), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                        Text(tr("Código", "Code") + ": " + failure).font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }

            Section(tr("Firmas instaladas", "Installed signatures")) {
                if activeApps.isEmpty {
                    Text(snapshot == nil ? tr("Registro no disponible", "Snapshot unavailable") : tr("No hay apps activas registradas", "No recorded active apps")).foregroundStyle(.secondary)
                }
                ForEach(activeApps) { app in
                    let health = BloomSignExpiryHealth.classify(app.expiration)
                    HStack(spacing: 12) {
                        Image(systemName: "app.fill").font(.title2).foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.name).font(.body.weight(.medium))
                            Text(app.expiration, style: .date).font(.caption).foregroundStyle(.secondary)
                            if verifiedIDs.contains(app.id) {
                                Label(tr("Fecha extendida", "Date extended"), systemImage: "checkmark.circle.fill").font(.caption2).foregroundStyle(.green)
                            }
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 4) {
                            Group {
                                if health == .expired { Text(tr("Vencida", "Expired")) }
                                else { Text(app.expiration, style: .relative) }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(health == .expired || health == .urgent ? Color.red : health == .soon ? Color.orange : Color.green)
                            Image(systemName: health == .expired || health == .urgent ? "exclamationmark.circle" : "clock").font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 3)
                }
                NavigationLink {
                    BloomSignNativeAppsView()
                } label: {
                    Label(tr("Administrar o renovar una app", "Manage or refresh one app"), systemImage: "square.stack")
                }.disabled(locked)
            }
            Section {
                if !BloomSignSourceAdapter.available {
                    Text(tr("El motor de firma no está disponible en esta compilación.", "Signing engine unavailable in this build.")).foregroundStyle(.secondary)
                }
                if receipt != nil {
                    Button(tr("Descartar comprobación anterior", "Clear previous verification")) {
                        BloomSignRenewalAdapter.clear()
                        reload()
                    }.disabled(locked)
                }
                Text(tr("Las fechas provienen del registro del motor; no son una comprobación criptográfica ni un inventario en tiempo real de iOS. La renovación utiliza el sistema original de firma.", "Dates come from the engine snapshot; they are not cryptographic verification or a live iOS inventory. Refresh uses the original signing pipeline."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(tr("Renovación", "Renewal"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(locked)
        .onAppear { reload() }
        .onChange(of: scenePhase) { phase in if phase == .active { reload() } }
        .alert(tr("¿Renovar todas las firmas?", "Refresh all signatures?"), isPresented: $confirm) {
            Button(tr("Renovar", "Refresh")) { start() }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("El motor decidirá qué apps activas puede renovar. Mantén BloomBox abierto; si se interrumpe, comprueba las fechas antes de reintentar.", "The engine decides which active apps it can refresh. Keep BloomBox open; if interrupted, check dates before retrying."))
        }
    }

    private func safeCode(_ error: Error) -> String {
        let code = (error as NSError).localizedDescription
        let allowed = ["busy", "account", "shared-container", "source-api-unavailable", "liveprocess-unavailable", "signer-container-unavailable", "listener-unavailable", "interrupted", "launch-failed", "launch-timeout", "operation-timeout", "connection-failed", "refresh-not-confirmed", "engine-error", "unsupported"]
        return allowed.contains(code) ? code : "not-confirmed"
    }
    private func errorText(_ code: String) -> String {
        switch code {
        case "busy": return tr("Ya hay una operación de firma en curso.", "A signing operation is already running.")
        case "account": return tr("Revisa tu sesión de Apple.", "Check your Apple account session.")
        case "launch-timeout", "launch-failed", "liveprocess-unavailable", "connection-failed", "listener-unavailable":
            return tr("No se pudo conectar con el motor de firma.", "Could not connect to the signing engine.")
        case "operation-timeout", "interrupted":
            return tr("Operación interrumpida o fuera de tiempo. Actualiza la lista antes de reintentar.", "Operation interrupted or timed out. Update the list before retrying.")
        case "refresh-not-confirmed":
            return tr("El motor informó un fallo. Algunas apps podrían haberse renovado; revisa las fechas.", "Engine reported a failure. Some apps may have refreshed; check dates.")
        case "vpn-connection":
            return tr("Falló la conexión VPN. Auto Fix reintenta una sola vez si ninguna app fue renovada; revisa las fechas y la VPN.", "VPN connection failed. Auto Fix retries once only when no app was renewed; check dates and VPN.")
        default: return tr("No se confirmó la operación. Revisa la cuenta y la conexión.", "Operation not confirmed. Check account and connection.")
        }
    }
    @MainActor private func reload() {
        snapshot = BloomSignEmbeddedStatusAdapter.readPublishedApps()
        receipt = BloomSignRenewalAdapter.receipt()
        if #available(iOS 16.2, *) {
            Task { await BloomBoxExpiryReminderCenter.shared.synchronize() }
        }
    }
    @MainActor private func check() {
        guard !locked else { return }
        checking = true
        failure = nil
        Task { @MainActor in
            defer { checking = false; reload() }
            do { try await BloomSignSourceAdapter.refreshPublishedApps() }
            catch { failure = safeCode(error) }
        }
    }
    @MainActor private func start() {
        guard !locked, BloomSignSourceAdapter.available else { return }
        busy = true
        failure = nil
        progress = 0
        completed = false
        Task { @MainActor in
            defer { busy = false; reload() }
            do {
                try await BloomSignRenewalAdapter.renewDirectly { value in
                    Task { @MainActor in
                        if busy, value.isFinite { progress = max(progress, min(value, 1)) }
                    }
                }
                completed = true
            } catch { failure = safeCode(error) }
        }
    }
}


/// Native controls; no guest launch from this screen. Changes are acknowledged
/// by the actual signer at its next cold start, not by an optimistic UI toggle.
struct BloomSignNativePreferencesView: View {
    let keys: [BloomSignPreference]
    let heading: String
    var showPairing = false
    var showAutomation = false
    var accentHex = "8A6CF4"
    @Environment(\.colorScheme) private var scheme
    @AppStorage(BloomBoxAutomaticPolicy.renewalKey) private var automaticRenewal = true
    @AppStorage(BloomBoxAutomaticPolicy.cleanupKey) private var automaticCleanup = true
    @AppStorage(BloomBoxAutomaticPolicy.alertsKey) private var importantNotifications = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var states: [BloomSignPreference: BloomSignPreferenceStatus] = [:]
    @State private var available = false
    @State private var pairingHost = false
    @State private var pairingSigner = false
    @State private var pairingMatches = false
    @State private var failed = false
    @State private var applying = false
    @State private var choosePairing = false
    @State private var confirmSync = false
    @State private var applied = false
    @State private var localVPNRepairResult: String?
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }

    private func label(_ key: BloomSignPreference) -> String {
        switch key {
        case .backgroundRefresh: return tr("Renovación en segundo plano", "Background refresh")
        case .cellularRefresh: return tr("Renovar con datos móviles", "Refresh on cellular")
        case .keepScreenAwake: return tr("Mantener pantalla activa", "Keep screen awake")
        case .autoLaunch: return tr("Abrir app después de instalar", "Open app after install")
        case .customizeAppID: return tr("Elegir identificador al instalar", "Choose identifier during install")
        case .customizeProfile: return tr("Elegir perfil al instalar", "Choose profile during install")
        case .customizeName: return tr("Personalizar nombre al instalar", "Customize display name during install")
        case .reviewEntitlements: return tr("Revisar permisos solicitados", "Review requested entitlements")
        case .customizeIcon: return tr("Elegir icono al instalar", "Choose icon during install")
        case .localVPN: return tr("Usar VPN local", "Use local VPN")
        case .localAnisette: return tr("Anisette en el dispositivo", "On-device Anisette")
        case .disableAnisetteRotation: return tr("Desactivar rotación de Anisette", "Disable Anisette rotation")
        }
    }
    @ViewBuilder private var preferenceSections: some View {
            if showAutomation {
                bloomSignPanel(glass: showAutomation, accentHex: accentHex) {
                    Group {
                    Toggle(isOn: $automaticRenewal) {
                        Label(tr("Renovación automática de BloomBox", "Automatic BloomBox renewal"), systemImage: "arrow.clockwise")
                    }
                    Text(tr("Comprueba la firma al abrir BloomBox. Si la renovación falla por conexión VPN, Auto Fix repara la conexión y reintenta una sola vez cuando la firma no cambió.", "Checks the signature when BloomBox opens. On a VPN connection failure, Auto Fix repairs the connection and retries once only if the signature did not change."))
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle(isOn: $automaticCleanup) {
                        Label(tr("Limpieza automática", "Automatic cleanup"), systemImage: "trash")
                    }
                    Toggle(isOn: $importantNotifications) {
                        Label(tr("Notificaciones importantes", "Important notifications"), systemImage: "bell")
                    }.onChange(of: importantNotifications) { value in
                        Task {
                            if value { await BloomBoxUpdater.shared.requestNotifications() }
                            await BloomBoxUpdater.shared.syncSigningAlerts()
                        }
                    }
                    }
                }
                if #available(iOS 16.2, *) {
                    bloomSignPanel(glass: true, accentHex: accentHex) {
                        NavigationLink {
                            ManzanaExpiryReminderSettings()
                        } label: {
                            HStack {
                                Label(tr("Caducidad · Isla Dinámica (8 horas)", "Expiry · Dynamic Island (8 hours)"), systemImage: "clock.badge.exclamationmark")
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            }.foregroundStyle(.primary).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !available {
                bloomSignPanel(glass: showAutomation, accentHex: accentHex) {
                    Text(tr("No se puede acceder al grupo compartido del motor de firma.", "Signing engine shared group is unavailable.")).foregroundStyle(.secondary)
                }
            }
            bloomSignPanel(glass: showAutomation, accentHex: accentHex) {
                ForEach(keys) { key in
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(label(key), isOn: Binding(
                            get: { states[key]?.value ?? key.defaultValue },
                            set: { value in
                                do { try BloomSignPreferencesAdapter.set(key, value: value); failed = false }
                                catch { failed = true }
                                reload()
                            }
                        )).disabled(!available || applying)
                        if states[key]?.pending == true {
                            Text(tr("Guardado · pendiente de aplicar al iniciar el motor", "Saved · pending engine startup"))
                                .font(.caption).foregroundStyle(.orange)
                        } else if states[key]?.known != true {
                            Text(tr("Valor predeterminado · aún sin confirmar", "Default · not yet confirmed"))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(tr("Valor registrado", "Recorded value")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: { EmptyView() } footer: {
                Text(tr("Los cambios se guardan en BloomBox. Pulsa Aplicar para iniciar el motor sin mostrar su interfaz y confirmar los ajustes.", "Changes are saved in BloomBox. Tap Apply to start the engine without showing its UI and confirm settings."))
            }
            // Signer Auto Fix is separate from JIT Auto Fix. The only automated
            // change is the signer's allowlisted "Use Local VPN" boolean.
            if keys.contains(.localVPN) {
                bloomSignPanel(glass: showAutomation, accentHex: accentHex) {
                    Label(tr("VPN de firma · LocalDevVPN o Clash Mi", "Signing VPN · LocalDevVPN or Clash Mi"),
                          systemImage: "network")
                    Text(tr(
                        "Clash Mi requiere el perfil Loopback. Para la renovación con SideStore/BloomSign, comprueba Use Local VPN y, si la conexión falla, Device IP 10.7.0.1 y RemotePair Port 49152 (o el puerto descubierto).",
                        "Clash Mi requires the Loopback profile. For SideStore/BloomSign renewal, check Use Local VPN and, if the connection fails, Device IP 10.7.0.1 and RemotePair Port 49152 (or the discovered port)."
                    )).font(.footnote).foregroundStyle(.secondary)
                    Label(
                        BloomBoxAutoRenewal.tunnelPresent
                            ? tr("Túnel VPN detectado (renovación aún sin comprobar)", "VPN tunnel detected (renewal not yet verified)")
                            : tr("No se detecta túnel VPN local", "No local VPN tunnel detected"),
                        systemImage: BloomBoxAutoRenewal.tunnelPresent ? "checkmark.circle" : "exclamationmark.triangle"
                    ).font(.footnote).foregroundStyle(.secondary)
                    Button {
                        repairLocalVPNForSigning()
                    } label: {
                        Label(tr("Auto Fix · VPN de firma", "Auto Fix · Signing VPN"), systemImage: "wrench.and.screwdriver")
                    }
                    .disabled(applying || !available || !BloomSignSourceAdapter.available)
                    .accessibilityIdentifier("bloombox.signing.vpnAutoFix")
                    if let localVPNRepairResult {
                        Text(localVPNRepairResult).font(.footnote).foregroundStyle(.secondary)
                    }
                    Link(destination: URL(string: "https://iamgasgass.github.io/iLoaderX/loopback.html")!) {
                        Label(tr("Configurar Loopback en Clash Mi", "Set up Loopback in Clash Mi"),
                              systemImage: "arrow.up.right.square")
                    }
                    Text(tr(
                        "Auto Fix solo activa y aplica el ajuste de VPN local del motor de firma si hace falta. No modifica ajustes de Clash Mi, la IP de SideStore, el pairing, la cuenta ni las apps.",
                        "Auto Fix only enables and applies the signer's local VPN preference if needed. It cannot change Clash Mi settings, SideStore's device IP, pairing, your account or installed apps."
                    )).font(.caption).foregroundStyle(.secondary)
                }
            }
            if showAutomation {
                bloomSignPanel(glass: true, accentHex: accentHex) {
                    NavigationLink {
                        BloomSignNativePreferencesView(
                            keys: [.localVPN], heading: tr("Conexión y Auto Fix", "Connection & Auto Fix"),
                            showPairing: true, accentHex: accentHex
                        )
                    } label: {
                        Label(tr("Reparar VPN de renovación", "Repair renewal VPN"),
                              systemImage: "network.badge.shield.half.filled")
                    }
                }
            }
            if showPairing {
                bloomSignPanel(glass: showAutomation, accentHex: accentHex) {
                    Label(pairingHost ? tr("BloomBox: archivo válido", "BloomBox: valid file") : tr("BloomBox: sin archivo remoto válido", "BloomBox: no valid remote file"), systemImage: pairingHost ? "checkmark.circle" : "questionmark.circle")
                    Label(pairingSigner ? tr("Firma: archivo válido", "Signer: valid file") : tr("Firma: sin archivo remoto válido", "Signer: no valid remote file"), systemImage: pairingSigner ? "checkmark.circle" : "questionmark.circle")
                    if pairingHost && pairingSigner {
                        Text(pairingMatches ? tr("Los archivos coinciden.", "Files match.") : tr("Los archivos no coinciden.", "Files differ.")).font(.caption).foregroundStyle(.secondary)
                    }
                    Button(tr("Usar pairing de BloomBox para firma", "Use BloomBox pairing for signing")) { confirmSync = true }
                        .disabled(applying || !pairingHost || !BloomSignSourceAdapter.available)
                    Button(tr("Importar pairing para firma", "Import signer pairing")) { choosePairing = true }
                        .disabled(applying || !BloomSignSourceAdapter.available)
                    Text(tr("La importación reemplaza solo el pairing remoto de firma. No modifica el pairing de JIT ni confirma la conexión al dispositivo.", "Import replaces only the remote signer pairing. It does not alter JIT pairing or prove device connectivity.")).font(.caption).foregroundStyle(.secondary)
                } header: { Text(tr("Emparejamiento remoto", "Remote pairing")) }
            }
            if failed {
                Text(tr("No se pudo guardar el cambio.", "Could not save the change.")).foregroundStyle(.orange)
            }
            bloomSignPanel(glass: showAutomation, accentHex: accentHex) {
                Group {
                Button(tr("Aplicar ajustes ahora", "Apply settings now")) { performApply() }
                    .disabled(applying || !available || !BloomSignSourceAdapter.available)
                Button(tr("Comprobar estado", "Check status")) { reload() }.disabled(applying)
                if applying { ProgressView() }
                if applied { Text(tr("Operación completada. Revisa el estado de cada ajuste.", "Operation finished. Check each setting status.")).font(.caption).foregroundStyle(.secondary) }
                }
            }
    }

    var body: some View {
        Group {
            if showAutomation {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) { preferenceSections }
                        .padding(16)
                }
            } else {
                Form { preferenceSections }
            }
        }
        .background {
            if showAutomation {
                ZStack {
                    RadialGradient(colors: [BloomBoxWizardPalette.color(accentHex).opacity(0.15), .clear], center: .topLeading, startRadius: 0, endRadius: 500)
                    BloomBoxWizardAmbientSymbols(isDark: scheme == .dark, accentHex: accentHex)
                }.ignoresSafeArea().allowsHitTesting(false)
            }
        }
        .tint(BloomBoxWizardPalette.color(accentHex))
        .fileImporter(isPresented: $choosePairing, allowedContentTypes: [.propertyList, .xml, .data]) { result in
            switch result {
            case .success(let url): performApply(pairing: true, url: url)
            case .failure: failed = true
            }
        }
        .alert(tr("¿Reemplazar pairing de firma?", "Replace signer pairing?"), isPresented: $confirmSync) {
            Button(tr("Confirmar", "Confirm")) { performApply(pairing: true) }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("Se utilizará el archivo remoto guardado en BloomBox. El pairing de JIT no cambia.", "The remote file saved in BloomBox will be used. JIT pairing is unchanged."))
        }
        .navigationTitle(heading)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reload() }
        .onChange(of: scenePhase) { phase in if phase == .active { reload() } }
    }

    /// An explicit, reversible repair of one signer preference. It never
    /// resets pairing, alters VPN profiles or triggers a renewal attempt.
    @MainActor private func repairLocalVPNForSigning() {
        guard !applying, available, BloomSignSourceAdapter.available else { return }
        applying = true
        failed = false
        localVPNRepairResult = nil
        Task { @MainActor in
            defer { applying = false; reload() }
            do {
                let current = BloomSignPreferencesAdapter.status(.localVPN)
                if !current.value || current.pending || !current.known {
                    try BloomSignPreferencesAdapter.set(.localVPN, value: true)
                    try await BloomSignSourceAdapter.applyPreferences()
                }
                let verified = BloomSignPreferencesAdapter.status(.localVPN)
                guard verified.value && verified.known && !verified.pending else {
                    localVPNRepairResult = tr(
                        "Ajuste enviado, pero el motor aún no lo confirma. Revisa el estado antes de renovar.",
                        "Setting submitted, but not yet confirmed by the engine. Check status before refreshing."
                    )
                    return
                }
                localVPNRepairResult = BloomBoxAutoRenewal.tunnelPresent
                    ? tr("VPN local habilitada en BloomSign. Comprueba la renovación; aún no se ha realizado una firma.",
                         "Local VPN enabled in BloomSign. Test a refresh; no signature has been refreshed yet.")
                    : tr("VPN local habilitada. Ahora conecta LocalDevVPN o Clash Mi con Loopback.",
                         "Local VPN enabled. Now connect LocalDevVPN or Clash Mi with Loopback.")
            } catch {
                failed = true
                localVPNRepairResult = tr(
                    "No se pudo confirmar el ajuste. Conservamos pairing y certificados. Revisa la conexión.",
                    "Could not confirm the setting. Pairing and certificates were preserved. Check the connection."
                )
            }
        }
    }

    @MainActor private func performApply(pairing: Bool = false, url: URL? = nil) {
        guard !applying else { return }
        applying = true
        failed = false
        applied = false
        Task { @MainActor in
            defer { applying = false; reload() }
            do {
                if pairing { try await BloomSignSourceAdapter.importPairing(from: url) }
                else { try await BloomSignSourceAdapter.applyPreferences() }
                applied = true
            } catch { failed = true }
        }
    }

    @MainActor private func reload() {
        available = BloomSignPreferencesAdapter.available
        states = Dictionary(uniqueKeysWithValues: keys.map { ($0, BloomSignPreferencesAdapter.status($0)) })
        if showPairing {
            let result = BloomSignPreferencesAdapter.pairingStatus()
            pairingHost = result.host
            pairingSigner = result.signer
            pairingMatches = result.matches
        }
    }
}


struct BloomSignDeveloperInventoryView: View {
    @State private var inventory: BloomSignDeveloperInventory?
    @State private var busy = false
    @State private var failed = false
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }
    var body: some View {
        List {
            Section {
                Button {
                    guard !busy else { return }
                    busy = true
                    failed = false
                    Task { @MainActor in
                        defer { busy = false }
                        do { inventory = try await BloomSignSourceAdapter.inventory { _ in } }
                        catch { failed = true }
                    }
                } label: {
                    Label(tr("Consultar cuenta de desarrollador", "Fetch developer account"), systemImage: "arrow.clockwise")
                }.disabled(busy || !BloomSignSourceAdapter.available)
                if busy { ProgressView() }
                if failed { Text(tr("No se pudo consultar. Revisa la cuenta y conexión.", "Could not fetch. Check account and connection.")).foregroundStyle(.orange) }
                if !BloomSignSourceAdapter.available {
                    Text(tr("API del motor no disponible.", "Engine API unavailable.")).foregroundStyle(.secondary)
                }
            } footer: {
                Text(tr("Consulta real a Apple mediante el motor integrado. Solo lectura; no se exportan claves, tokens ni identificadores de dispositivos.", "Real Apple query through the embedded engine. Read-only; no keys, tokens or device identifiers exported."))
            }
            if let inventory {
                inventorySection(tr("Certificados", "Certificates"), inventory.certificates)
                inventorySection(tr("Perfiles", "Profiles"), inventory.profiles)
                inventorySection(tr("Dispositivos", "Devices"), inventory.devices)
                inventorySection("App IDs", inventory.appIDs)
                if inventory.truncated { Text(tr("Lista limitada a 500 por categoría.", "List limited to 500 per category.")).font(.caption) }
            }
        }
        .navigationTitle(tr("Cuenta de desarrollador", "Developer account"))
        .navigationBarTitleDisplayMode(.inline)
    }
    private func inventorySection(_ title: String, _ names: [String]) -> some View {
        Section(title) {
            if names.isEmpty { Text(tr("Sin elementos", "No items")).foregroundStyle(.secondary) }
            ForEach(Array(names.enumerated()), id: \.offset) { row in Text(row.element) }
        }
    }
}


/// Read and mutate the existing source database through the source-engine API.
struct BloomSignSourcesView: View {
    @State private var inventory: BloomSignSourceInventory?
    @State private var input = ""
    @State private var pending: URL?
    @State private var removing = false
    @State private var confirm = false
    @State private var busy = false
    @State private var failed = false
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }
    var body: some View {
        Form {
            Section {
                TextField(tr("URL HTTPS del repositorio", "HTTPS source URL"), text: $input)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .disabled(busy)
                Button(tr("Agregar repositorio", "Add source")) {
                    pending = BloomSignSourceURLPolicy.parse(input)
                    removing = false
                    confirm = pending != nil
                }.disabled(busy || BloomSignSourceURLPolicy.parse(input) == nil || !BloomSignSourceAdapter.available)
                Button(tr("Consultar repositorios", "Load sources")) { load() }
                    .disabled(busy || !BloomSignSourceAdapter.available)
                if busy { ProgressView() }
                if failed { Text(tr("No se confirmó la operación. Actualiza la lista antes de reintentar.", "Operation not confirmed. Reload the list before retrying.")).foregroundStyle(.orange) }
            } footer: {
                Text(tr("Solo agrega repositorios en los que confíes. No se aceptan enlaces con credenciales ni tokens.", "Only add sources you trust. URLs with credentials or tokens are not accepted."))
            }
            if let inventory {
                Section(tr("Repositorios instalados", "Installed sources")) {
                    if inventory.sources.isEmpty { Text(tr("Sin repositorios visibles", "No visible sources")).foregroundStyle(.secondary) }
                    ForEach(inventory.sources) { source in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(source.name).font(.headline)
                            Text(source.url).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                            if source.removable {
                                Button(tr("Eliminar repositorio", "Remove source"), role: .destructive) {
                                    pending = BloomSignSourceURLPolicy.parse(source.url)
                                    removing = true
                                    confirm = pending != nil
                                }.disabled(busy)
                            }
                        }
                    }
                    if inventory.omitted > 0 { Text(tr("Hay repositorios no mostrados por seguridad o límite de lista.", "Some sources were omitted for safety or list limits.")).font(.caption) }
                }
            }
        }
        .navigationTitle(tr("Repositorios", "Sources"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(removing ? tr("¿Eliminar repositorio?", "Remove source?") : tr("¿Confías en este repositorio?", "Do you trust this source?"), isPresented: $confirm) {
            Button(removing ? tr("Eliminar", "Remove") : tr("Agregar", "Add"), role: removing ? .destructive : nil) {
                if let pending { load(url: pending, remove: removing) }
            }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text((pending?.absoluteString ?? "") + "\n\n" + (removing ? tr("Las apps instaladas se conservarán, pero dejarán de recibir actualizaciones de esta fuente.", "Installed apps remain, but will no longer receive updates from this source.") : tr("El motor descargará y validará esta fuente.", "The engine will download and validate this source.")))
        }
    }
    @MainActor private func load(url: URL? = nil, remove: Bool = false) {
        guard !busy else { return }
        busy = true
        failed = false
        Task { @MainActor in
            defer { busy = false }
            do {
                inventory = try await BloomSignSourceAdapter.sources(url: url, remove: remove)
                if url != nil && !remove { input = "" }
            } catch { failed = true }
        }
    }
}


struct BloomSignManagementView: View {
    let certificates: Bool
    @State private var data: BloomSignManagementReply?
    @State private var busy = false
    @State private var failed = false
    @State private var confirmed = false
    @State private var action = "list"
    @State private var target: BloomSignManagementReply.Row?
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }
    var body: some View {
        List {
            Section {
                Button(tr("Consultar", "Load")) { execute("list") }.disabled(busy || !BloomSignSourceAdapter.available)
                if certificates {
                    Button(tr("Crear certificado de desarrollo", "Create development certificate")) {
                        action = "certificate-create"; target = nil; confirmed = true
                    }.disabled(busy || !BloomSignSourceAdapter.available)
                } else {
                    Button(tr("Sincronizar catálogo de servidores", "Sync server catalog")) { execute("anisette-sync") }
                        .disabled(busy || !BloomSignSourceAdapter.available)
                }
                if busy { ProgressView() }
                if failed { Text(tr("Operación no confirmada. Consulta el estado antes de reintentar.", "Operation not confirmed. Reload before retrying.")).foregroundStyle(.orange) }
            } footer: {
                Text(certificates ? tr("Los certificados se conservan en el llavero del motor. Crear uno puede consumir un espacio de certificados.", "Certificates stay in the engine keychain. Creating one may consume a certificate slot.") : tr("Solo servidores HTTPS existentes en el catálogo del motor. La selección se guarda; el modo local y la rotación pueden cambiar cuál se usa.", "Only existing HTTPS servers from the engine catalog. Selection is saved; local mode and rotation may affect which is used."))
            }
            if let data {
                ForEach(certificates ? data.certificates : data.servers) { row in
                    HStack {
                        Text(row.name)
                        Spacer()
                        if row.active { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                        else {
                            Button(certificates ? tr("Activar", "Activate") : tr("Elegir", "Select")) {
                                target = row; action = certificates ? "certificate-activate" : "anisette-select"; confirmed = true
                            }.disabled(busy)
                        }
                    }
                }
            }
        }
        .navigationTitle(certificates ? tr("Certificados locales", "Local certificates") : "Anisette")
        .navigationBarTitleDisplayMode(.inline)
        .alert(tr("¿Confirmar cambio?", "Confirm change?"), isPresented: $confirmed) {
            Button(tr("Confirmar", "Confirm")) { execute(action, target: target?.id) }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(target?.name ?? tr("Se solicitará un nuevo certificado de desarrollo a Apple.", "A new development certificate will be requested from Apple."))
        }
    }
    @MainActor private func execute(_ action: String, target: String? = nil) {
        guard !busy else { return }
        busy = true
        failed = false
        Task { @MainActor in
            defer { busy = false }
            do { data = try await BloomSignSourceAdapter.manage(action: action, target: target) }
            catch { failed = true }
        }
    }
}


private struct BloomSignEncryptedCertificateDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents, bytes.count <= 4_194_304 else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BloomSignSigningAssetsView: View {
    @State private var inventory: BloomSignManagementReply?
    @State private var apps: [BloomSignPublishedApp] = []
    @State private var busy = false
    @State private var operationFailed = false
    @State private var done = false
    @State private var importing = false
    @State private var importCertificate = true
    @State private var exporting = false
    @State private var document: BloomSignEncryptedCertificateDocument?
    @State private var selectedApp = ""
    @State private var target = ""
    @State private var action = ""
    @State private var title = ""
    @State private var confirm = false
    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }

    var body: some View {
        List {
            Section {
                Button(tr("Actualizar inventario local", "Reload local inventory")) { perform("list") }
                Button(tr("Consultar certificados de Apple", "Fetch Apple certificates")) { perform("certificate-list-remote") }
                Button(tr("Importar certificado P12", "Import P12 certificate")) { importCertificate = true; importing = true }
                Button(tr("Importar perfil de firma", "Import provisioning profile")) { importCertificate = false; importing = true }
                if busy { ProgressView() }
                if operationFailed { Text(tr("Operación no confirmada. Revisa el estado antes de reintentar.", "Operation not confirmed. Check status before retrying.")).foregroundStyle(.orange) }
                if done { Text(tr("Operación confirmada por el motor.", "Operation confirmed by engine.")).foregroundStyle(.green) }
            }.disabled(busy || !BloomSignSourceAdapter.available)
            if let inventory {
                Section(tr("Certificados locales", "Local certificates")) {
                    ForEach(inventory.certificates) { row in
                        VStack(alignment: .leading) {
                            Text(row.name)
                            if row.active { Label(tr("Activo", "Active"), systemImage: "checkmark.circle").foregroundStyle(.green) }
                            Button(tr("Exportar P12 protegido", "Export protected P12")) { ask("export", row.id, row.name) }.disabled(busy)
                            if !row.active {
                                Button(tr("Eliminar copia local", "Delete local copy"), role: .destructive) { ask("certificate-delete", row.id, row.name) }.disabled(busy)
                            }
                        }
                    }
                }
                Section(tr("Certificados de Apple", "Apple certificates")) {
                    ForEach(inventory.remoteCertificates ?? []) { row in
                        VStack(alignment: .leading) {
                            Text(row.name)
                            if !row.active {
                                Button(tr("Revocar en Apple", "Revoke at Apple"), role: .destructive) { ask("certificate-revoke", row.id, row.name) }.disabled(busy)
                            }
                        }
                    }
                }
                Section(tr("Perfiles locales y asignación", "Local profiles and assignment")) {
                    Picker(tr("Aplicación", "Application"), selection: $selectedApp) {
                        Text(tr("Seleccionar app", "Select app")).tag("")
                        ForEach(apps) { app in Text(app.name).tag(app.id) }
                    }.disabled(busy)
                    ForEach(inventory.profiles ?? []) { row in
                        VStack(alignment: .leading) {
                            Text(row.name)
                            Text(row.active ? tr("Listo para firmar", "Ready to sign") : tr("Sin certificado compatible o no válido", "No matching certificate or invalid")).font(.caption).foregroundStyle(.secondary)
                            if row.active {
                                Button(tr("Asignar a la app seleccionada", "Assign to selected app")) {
                                    ask("profile-assign", selectedApp + "|" + row.id, row.name)
                                }.disabled(busy || selectedApp.isEmpty)
                            }
                            Button(tr("Eliminar perfil local", "Delete local profile"), role: .destructive) { ask("profile-delete", row.id, row.name) }.disabled(busy)
                        }
                    }
                    Button(tr("Usar perfil automático para esta app", "Use automatic profile for this app")) {
                        ask("profile-unassign", selectedApp, selectedApp)
                    }.disabled(busy || selectedApp.isEmpty)
                }
            }
        }
        .navigationTitle(tr("Certificados y perfiles", "Certificates and profiles"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .onAppear {
            apps = BloomSignEmbeddedStatusAdapter().snapshot().publishedApps?.apps.filter { BloomSignAppAction.permits($0.id) } ?? []
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url):
                let certificate = importCertificate
                guard url.pathExtension.lowercased() == (certificate ? "p12" : "mobileprovision") else { operationFailed = true; return }
                task {
                    if certificate {
                        _ = try await BloomSignSourceAdapter.certificateFile(importing: url)
                        inventory = try await BloomSignSourceAdapter.manage()
                    } else { inventory = try await BloomSignSourceAdapter.importProfile(url) }
                }
            case .failure: operationFailed = true
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: UTType(filenameExtension: "p12") ?? .data, defaultFilename: "BloomSign-certificate.p12") { result in
            if case .failure = result { operationFailed = true }
            document = nil
        }
        .alert(tr("¿Confirmar operación?", "Confirm operation?"), isPresented: $confirm) {
            Button(tr("Continuar", "Continue"), role: action == "certificate-delete" || action == "certificate-revoke" || action == "profile-delete" ? .destructive : nil) {
                let op = action, value = target
                if op == "export" {
                    task {
                        guard let bytes = try await BloomSignSourceAdapter.certificateFile(exporting: value) else { throw CocoaError(.fileReadCorruptFile) }
                        document = BloomSignEncryptedCertificateDocument(data: bytes)
                        exporting = true
                    }
                } else { perform(op, target: value) }
            }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(title + "\n" + tr("Revocar certificados puede invalidar firmas incluso de otros dispositivos. El motor protege los certificados y perfiles que identifica como utilizados localmente. Exportar contiene una clave privada: conserva el archivo y su contraseña en un lugar seguro.", "Revoking certificates can invalidate signatures on other devices. The engine protects certificates and profiles identified as locally used. Export contains a private key: keep the file and password secure."))
        }
    }

    private func ask(_ action: String, _ target: String, _ title: String) {
        self.action = action; self.target = target; self.title = title; confirm = true
    }
    @MainActor private func perform(_ action: String, target: String? = nil) {
        task { inventory = try await BloomSignSourceAdapter.manage(action: action, target: target) }
    }
    @MainActor private func task(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true; done = false; operationFailed = false
        Task { @MainActor in
            defer { busy = false }
            do { try await operation(); done = true }
            catch { operationFailed = true }
        }
    }
}


/// News-style material applied once to the entire section.
struct BloomSignGlassCard<Content: View>: View {
    let accentHex: String
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let content: Content
    init(accentHex: String, @ViewBuilder content: () -> Content) {
        self.accentHex = accentHex
        self.content = content()
    }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if reduceTransparency {
                    shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
                } else {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(BloomBoxWizardPalette.color(accentHex).opacity(0.045)))
                }
            }
            .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.7).allowsHitTesting(false))
    }
}

@ViewBuilder
private func bloomSignPanel<C: View, H: View, F: View>(glass: Bool, accentHex: String,
    @ViewBuilder content: () -> C, @ViewBuilder header: () -> H, @ViewBuilder footer: () -> F) -> some View {
    if glass {
        VStack(alignment: .leading, spacing: 8) {
            header().font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            BloomSignGlassCard(accentHex: accentHex, content: content)
            footer().font(.caption).foregroundStyle(.secondary)
        }
    } else {
        Section(content: content, header: header, footer: footer)
    }
}
private func bloomSignPanel<C: View, H: View>(glass: Bool, accentHex: String,
    @ViewBuilder content: () -> C, @ViewBuilder header: () -> H) -> some View {
    bloomSignPanel(glass: glass, accentHex: accentHex, content: content, header: header, footer: { EmptyView() })
}
private func bloomSignPanel<C: View>(glass: Bool, accentHex: String,
    @ViewBuilder content: () -> C) -> some View {
    bloomSignPanel(glass: glass, accentHex: accentHex, content: content, header: { EmptyView() }, footer: { EmptyView() })
}

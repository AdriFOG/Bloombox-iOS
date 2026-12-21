// BloomBox: recovery UI only. Never read the sign-in fields, replay requests,
// change the selected server, reset ADI, or include error payloads in the alert.
enum BloomBoxLoginRecovery: Equatable {
    case serviceUnavailable, reprovision, disconnected, timedOut

    var engineCode: String {
        switch self {
        case .reprovision: return "login-reprovision-45061"
        case .serviceUnavailable: return "login-http-503"
        case .disconnected: return "login-network-disconnected"
        case .timedOut: return "login-network-timeout"
        }
    }

    static func classify(_ error: NSError) -> Self? {
        var candidate: NSError? = error
        var networkFailure: Self?
        for _ in 0..<4 {
            guard let current = candidate else { break }
            let details = [current.localizedDescription, current.localizedFailureReason ?? ""]
                .map { String($0.prefix(8192)).lowercased().replacingOccurrences(of: "−", with: "-") }
                .joined(separator: " ")
            if details.range(of: #"(?<![0-9])-45061(?![0-9])"#, options: .regularExpression) != nil ||
               (details.contains("not provisioned for this server") && details.contains("reprovision required")) {
                return .reprovision
            }
            if details.range(of: #"\b503\s+(service\s+)?(temporarily\s+)?unavailable\b|\bhttp(?:\s+status(?:\s+code)?)?\s*[:=]?\s*503\b"#,
                             options: .regularExpression) != nil {
                return .serviceUnavailable
            }
            if current.domain == NSURLErrorDomain {
                switch current.code {
                case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                    networkFailure = .disconnected
                case NSURLErrorTimedOut:
                    if networkFailure == nil { networkFailure = .timedOut }
                default: break
                }
            }
            candidate = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return networkFailure
    }
}

private extension AuthenticationViewController {
    @MainActor
    func bloomBoxPresentRecovery(for error: NSError) -> Bool {
        guard let recovery = BloomBoxLoginRecovery.classify(error),
              isViewLoaded, view.window != nil, presentedViewController == nil else { return false }

        if recovery == .reprovision, let settings = bloomBoxPresentingSettings() {
            // Return through the original Close path and then open the official
            // settings screen. No account action is performed on the user's behalf.
            dismiss(animated: true) { [weak self, weak settings] in
                self?.completionHandler?(nil)
                DispatchQueue.main.async { [weak settings] in settings?.bloomBoxOpenLoginRecoverySettings() }
            }
            return true
        }

        let isSpanish = (Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en")
            .lowercased().hasPrefix("es")
        func t(_ es: String, _ en: String) -> String { isSpanish ? es : en }

        let title: String
        let message: String
        switch recovery {
        case .serviceUnavailable:
            title = t("Servidor no disponible (503)", "Server unavailable (503)")
            message = t("El servidor no completó el inicio de sesión. Espera unos minutos y vuelve a intentarlo una vez. No necesitas cambiar tu contraseña ni reinstalar BloomBox.",
                        "The server did not complete sign-in. Wait a few minutes and try again once. You do not need to change your password or reinstall BloomBox.")
        case .disconnected:
            title = t("Se perdió la conexión", "Connection lost")
            message = t("Verifica el Wi-Fi o los datos móviles. Vuelve a iniciar sesión cuando regrese la conexión. No se cambió tu cuenta ni el servidor.",
                        "Check Wi-Fi or mobile data. Sign in once the connection returns. Your account and server were not changed.")
        case .timedOut:
            title = t("Se agotó el tiempo de conexión (−1001)", "Connection timed out (−1001)")
            message = t("La conexión no respondió a tiempo. Revisa la red y vuelve a intentar el inicio de sesión una vez.",
                        "The connection did not respond in time. Check your network and try signing in once more.")
        case .reprovision:
            title = t("SideStore necesita reparar la sesión (−45061)", "SideStore needs to repair the session (−45061)")
            message = t("Abre Personalizaciones de SideStore y confirma «Reset adi.pb (keep headers)». Después vuelve a iniciar sesión en el mismo servidor. BloomBox no hará el restablecimiento por ti.",
                        "Open SideStore User Customizations and confirm “Reset adi.pb (keep headers)”. Then sign in again on the same server. BloomBox won’t reset it for you.")
        }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        if (recovery == .serviceUnavailable || recovery == .timedOut), let settings = bloomBoxPresentingSettings() {
            alert.addAction(UIAlertAction(title: t("Comprobar servidores", "Check servers"), style: .default) { [weak self, weak settings] _ in
                guard let self, let settings else { return }
                self.dismiss(animated: true) { [weak self, weak settings] in
                    self?.completionHandler?(nil)
                    DispatchQueue.main.async { [weak settings] in settings?.bloomBoxOpenLoginRecoverySettings(servers: true) }
                }
            })
        }
        alert.addAction(UIAlertAction(title: t("Ver guía", "View guide"), style: .default) { _ in
            if let url = URL(string: "https://adrifog.github.io/Bloombox-iOS-Installer/nuevo.html?v=4#sidestore-login") {
                UIApplication.shared.open(url)
            }
        })
        alert.addAction(UIAlertAction(title: t("Entendido", "OK"), style: .cancel))
        present(alert, animated: true)
        return true
    }

    @MainActor
    func bloomBoxPresentingSettings() -> SettingsViewController? {
        var owner = navigationController?.presentingViewController ?? presentingViewController
        if let tabs = owner as? UITabBarController { owner = tabs.selectedViewController }
        if let navigation = owner as? UINavigationController { owner = navigation.topViewController }
        return owner as? SettingsViewController
    }
}

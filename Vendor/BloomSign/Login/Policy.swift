// AGPL-3.0-or-later. The policy has no credential, OTP, or identity inputs.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(SideSign)
import SideSign
#endif

struct BBLoginNotice: LocalizedError, CustomDebugStringConvertible, Sendable {
    typealias Stage = BBLoginAttempt.Stage
    enum Action: String, Sendable {
        case sync, wait, offline, timeout, denied, reauthenticate, credentials, code, unknown
        case provider, configuration, response, changed, busy, network, environmentMismatch, accountRejected
        case manualServer
    }
    enum Check: String, Sendable { case skipped, unchanged, updated, kept, failed }
    var check: Check = .skipped
    // Diagnostics are deliberately closed over typed fields, never NSError.userInfo.
    var debugDescription: String { diagnostic }
    var diagnostic: String {
        "stage=\(stage) class=\(action.rawValue) code=\(code.map(String.init) ?? "-") check=\(check.rawValue)"
    }
    let stage: Stage
    let code: Int?
    let action: Action

    init(_ stage: Stage, action: Action, status: Int? = nil) {
        self.stage = stage
        self.code = status
        self.action = action
    }

    static func transport(_ stage: Stage, _ failure: BBLoginAttempt.Failure) -> Self {
        if !failure.wait, [502, 503].contains(failure.code), stage != .anisette {
            return Self(stage, action: .response, status: failure.code)
        }
        return Self(stage, failure.code, wait: failure.wait)
    }

    init(_ stage: Stage, _ code: Int?, wait: Bool = false) {
        self.stage = stage
        self.code = code
        if wait { action = .wait; return }
        switch code ?? 0 {
        case 429, -22411, -20102, -21668: action = .wait
        case 1100: action = .reauthenticate
        case 401, 403: action = .denied
        case -1001: action = .timeout
        case -1009: action = .offline
        case -1003, -1004, -1005, -1206...(-1200): action = .network
        case 502 where stage == .sync, 503 where stage == .sync: action = .provider
        case -22406, -20101, -20209: action = .credentials
        case -21669: action = .code
        case -29004: action = stage == .apple ? .environmentMismatch : .unknown
        case -20970: action = stage == .apple ? .accountRejected : .unknown
        case 502, 503, -80045, -22441, -45063, -45061:
            action = stage == .apple || stage == .anisette ? .sync : .unknown
        default: action = .unknown
        }
    }

    var errorDescription: String? { message(Locale.preferredLanguages.first ?? "en") }
    func message(_ language: String) -> String {
        func t(_ es: String, _ en: String, _ pt: String) -> String {
            language.hasPrefix("es") ? es : (language.hasPrefix("pt") ? pt : en)
        }
        let name: String
        switch stage {
        case .anisette: name = "Anisette"
        case .apple: name = "Apple ID"
        case .verification: name = t("Verificación de Apple", "Apple verification", "Verificação da Apple")
        case .account: name = t("Cuenta Apple", "Apple Account", "Conta Apple")
        case .sync: name = t("Sincronización de Anisette", "Anisette sync", "Sincronização do Anisette")
        case .portal: name = t("Portal de Apple", "Apple portal", "Portal da Apple")
        }
        let detail: String
        switch action {
        case .wait:
            detail = stage == .anisette || stage == .sync ?
                t("Espera el plazo del servidor antes de continuar.", "Wait for the server limit to expire.", "Aguarde o prazo do servidor antes de continuar.") :
                t("Espera el plazo del servicio. No pidas otro código.", "Wait for the service limit to expire. Do not request another code.", "Aguarde o prazo do serviço. Não solicite outro código.")
        case .reauthenticate:
            detail = t("Sesión caducada. Vuelve a iniciar sesión normalmente.", "Session expired. Sign in again normally.", "Sessão expirada. Inicie a sessão novamente.")
        case .denied:
            detail = stage == .anisette || stage == .sync ?
                t("Acceso denegado. Revisa el servidor seleccionado.", "Access denied. Check the selected server.", "Acesso negado. Verifique o servidor selecionado.") :
                t("Revisa el acceso de tu cuenta con Apple.", "Check your account access with Apple.", "Verifique o acesso à sua conta com a Apple.")
        case .offline:
            detail = t("Sin conexión. Comprueba tu red.", "Offline. Check your network.", "Sem conexão. Verifique a rede.")
        case .timeout:
            detail = t("Tiempo agotado. Comprueba la conexión y el estado de la sesión.", "Timed out. Check connectivity and session status.", "Tempo esgotado. Verifique a conexão e o estado da sessão.")
        case .credentials:
            detail = t("Revisa la cuenta y la contraseña.", "Check your account and password.", "Confira a conta e a senha.")
        case .code:
            detail = t("Revisa el código enviado por Apple.", "Check the code sent by Apple.", "Confira o código enviado pela Apple.")
        case .configuration:
            detail = t("Revisa la selección y los ajustes de Anisette.", "Check your Anisette selection and settings.", "Confira o servidor e os ajustes do Anisette.")
        case .provider:
            detail = t("Ningún servidor Anisette de confianza devolvió una respuesta válida. Comprueba la red e inténtalo de nuevo.",
                       "No trusted Anisette server returned a valid response. Check the network and try again.",
                       "Nenhum servidor Anisette confiável devolveu uma resposta válida. Confira a rede e tente novamente.")
        case .manualServer:
            detail = t("El servidor Anisette seleccionado no respondió. Elige otro servidor o vuelve a Automático.",
                       "The selected Anisette server did not respond. Choose another server or switch back to Automatic.",
                       "O servidor Anisette selecionado não respondeu. Escolha outro servidor ou volte para Automático.")
        case .accountRejected:
            detail = t("Apple rechazó el inicio de sesión. Verifica la dirección de tu cuenta; este código no demuestra que la contraseña sea incorrecta. Espera antes de volver a intentar.",
                       "Apple rejected sign-in. Check your account address; this code does not establish that the password is incorrect. Wait before trying again.",
                       "A Apple rejeitou o início de sessão. Confira o endereço da conta; este código não confirma que a senha esteja incorreta. Aguarde antes de tentar novamente.")
        case .environmentMismatch:
            detail = t("Apple rechazó el entorno de autenticación. Si la recuperación no funciona, espera antes de volver a intentar.",
                       "Apple rejected the authentication environment. If recovery fails, wait before trying again.",
                       "A Apple rejeitou o ambiente de autenticação. Se a recuperação falhar, aguarde antes de tentar novamente.")
        case .network:
            detail = t("No se pudo conectar de forma segura. Revisa la red.", "Secure connection failed. Check the network.", "Falha na conexão segura. Verifique a rede.")
        case .changed:
            detail = t("La configuración cambió. Inicia sesión de nuevo.", "Settings changed. Start sign-in again.", "Os ajustes mudaram. Inicie a sessão novamente.")
        case .busy:
            detail = t("Ya hay una comprobación en curso.", "A check is already running.", "Já há uma verificação em andamento.")
        case .sync, .unknown, .response:
            if stage == .verification {
                detail = t("Verificación sin confirmar. Espera y no solicites otro código.", "Verification unconfirmed. Wait and do not request another code.", "Verificação não confirmada. Aguarde e não solicite outro código.")
            } else if stage == .portal || stage == .account {
                detail = t("Comprueba la sesión más tarde sin cerrarla.", "Check your session later without signing out.", "Confira a sessão mais tarde sem sair.")
            } else if stage == .apple && (code == 502 || code == 503 || action != .sync) {
                detail = t("Respuesta de Apple no válida o servicio ocupado. Espera antes de continuar.", "Invalid Apple response or busy service. Wait before continuing.", "Resposta inválida da Apple ou serviço ocupado. Aguarde antes de continuar.")
            } else if action == .response {
                detail = t("Respuesta no válida. Revisa el proveedor de Anisette.", "Invalid response. Check the Anisette provider.", "Resposta inválida. Confira o provedor do Anisette.")
            } else {
                detail = t("Revisa el servidor y la configuración de Anisette antes de continuar.", "Check the Anisette server and configuration before continuing.", "Verifique o servidor e a configuração do Anisette antes de continuar.")
            }
        }
        let suffix: String
        switch check {
        case .updated: suffix = t("Metadatos actualizados.", "Metadata updated.", "Metadados atualizados.")
        case .unchanged: suffix = t("Metadatos sin cambios.", "Metadata unchanged.", "Metadados sem alterações.")
        case .kept: suffix = t("Ajustes conservados.", "Settings preserved.", "Ajustes preservados.")
        case .failed, .skipped: suffix = ""
        }
        let text = name + (code.map { " (\($0))" } ?? "") + " · " + detail + (suffix.isEmpty ? "" : " " + suffix)
        if stage == .anisette || stage == .sync {
            BBAnisetteDiag.log("user-facing", shown: code)
        }
        return text
    }
}

// Ordinary metadata-only retries must preserve provisioning and identity.
enum BBLoginIdentity {
    static let serverKey = "BBAnisetteIdentityServer"

    static func existing(_ identifier: String?, _ blob: String?) -> String? {
        guard let identifier, UUID(uuidString: identifier) != nil || Data(base64Encoded: identifier)?.count == 16,
              let blob, let data = Data(base64Encoded: blob), !data.isEmpty else { return nil }
        return identifier
    }

    static func uuid(_ identifier: String?) -> UUID? {
        guard let identifier else { return nil }
        if let parsed = UUID(uuidString: identifier) { return parsed }
        guard let data = Data(base64Encoded: identifier), data.count == 16 else { return nil }
        return data.withUnsafeBytes { UUID(uuid: $0.load(as: uuid_t.self)) }
    }

    static func recordedServer() -> String? {
        let value = UserDefaults.standard.string(forKey: serverKey)
        guard let value, BBPublicClient.trusted(value) else { return nil }
        return value
    }

    static func rememberServer(_ address: String) {
        guard BBPublicClient.trusted(address) else { return }
        UserDefaults.standard.set(address, forKey: serverKey)
    }

    static func forgetServer() {
        UserDefaults.standard.set(nil, forKey: serverKey)
    }
}

struct BBPublicClient: Equatable, Sendable {
    let client: String
    let agent: String
    let xcode: String?

    func matches(_ config: AnisetteConfig) -> Bool {
        client == config.clientInfo && agent == config.userAgent && (xcode == nil || xcode == config.customXcodeVersion)
    }

    static let trustedServers = ["https://new.ani.sidestore.io", "https://mac-ani.jkcoxson.com", "https://ani.sidestore.io"]

    static func trusted(_ address: String) -> Bool {
        trustedServers.contains(address)
    }

    static func decode(_ data: Data) -> Self? {
        guard (1...32768).contains(data.count),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func value(_ keys: [String]) -> String? {
            let fields = keys.compactMap { json[$0] }
            guard let first = fields.first as? String, fields.allSatisfy({ ($0 as? String) == first }),
                  !first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  first.utf8.count <= 1024, first.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
            return first
        }
        let versions = ["custom_xcode_version", "customXcodeVersion", "X-Xcode-Version", "xcodeVersion"]
        let version = value(versions)
        guard let client = value(["client_info", "clientInfo", "X-Mme-Client-Info"]),
              let agent = value(["user_agent", "userAgent", "User-Agent"]),
              version != nil || !versions.contains(where: { json[$0] != nil }) else { return nil }
        // Apple has answered a client info spelled "<macOS;" with HTTP 503 since November 2026;
        // "<Mac OS X;" names the same Mac. Same normalization as siboot / SideSign 7167e5d.
        return Self(client: BBClientInfo.normalize(client), agent: agent, xcode: version)
    }
}

enum BBLoginBudget {
    // This loop is scoped to one explicit credential submission and never
    // includes team selection, certificate provisioning or registration.
    static func run<T>(selected: String, check: () async throws -> Void,
                       attempt: (BBLoginAttempt) async throws -> T,
                       repair: () async throws -> Bool,
                       recoverEnvironment: () async throws -> Bool = { false }) async throws -> T {
        var recoveringEnvironment = false
        for pass in 0...1 {
            try await check()
            try Task.checkCancellation()
            let trace = BBLoginAttempt(selected: selected, recoverEnvironment: recoveringEnvironment)
            do {
                return try await BBLoginAttempt.$current.withValue(trace) { try await attempt(trace) }
            } catch let failure as BBLoginAttempt.Failure {
                let issue = BBLoginNotice.transport(trace.stage, failure)
                guard pass == 0, failure.confirmed, BBPublicClient.trusted(selected) else { throw issue }
                try await check()
                try Task.checkCancellation()
                switch issue.action {
                case .sync:
                    guard try await repair() else { throw issue }
                case .environmentMismatch, .accountRejected:
                    // One isolated fresh-identity recovery on an explicitly submitted
                    // first login (-29004 or reused-saved-identity -20970 per SideSign 1127a43);
                    // no server rotation, no replay after verification or limits.
                    guard try await recoverEnvironment() else { throw issue }
                    recoveringEnvironment = true
                default: throw issue
                }
            }
        }
        throw CancellationError()
    }
}


// BloomBox contributors — AGPL-3.0-or-later.
// This adapter uses the original SignInOperation, not a parallel Apple login.
// Credentials and verification codes travel only through the live XPC reply.
import Foundation
import SideSign

typealias BloomSignAuthPrompt = @Sendable (String, @escaping @Sendable (String?) -> Void) -> Void

final class BloomSignAuthHandler: SignInHandler, AnisetteServerHandler, @unchecked Sendable {
    private let prompt: BloomSignAuthPrompt
    init(prompt: @escaping BloomSignAuthPrompt) { self.prompt = prompt }

    @MainActor private func ask(_ kind: String, labels: [String] = []) async throws -> [String] {
        try Task.checkCancellation()
        guard labels.count <= 30, labels.allSatisfy({ $0.utf8.count <= 512 }),
              let data = try? JSONSerialization.data(withJSONObject: ["kind": kind, "labels": labels]),
              let json = String(data: data, encoding: .utf8) else { throw OperationError.cancelled }
        let reply: String? = await withCheckedContinuation { continuation in
            prompt(json) { response in continuation.resume(returning: response) }
        }
        try Task.checkCancellation()
        guard let reply, reply.utf8.count <= 8192,
              let values = try? JSONDecoder().decode([String].self, from: Data(reply.utf8)),
              values.count <= 2 else { throw OperationError.cancelled }
        return values
    }

    @MainActor func assetPassword(exporting: Bool) async throws -> String {
        let values = try await ask(exporting ? "certificate-export-password" : "certificate-import-password")
        guard values.count == 1, values[0].utf8.count <= 4096,
              !exporting || values[0].count >= 12 else { throw OperationError.cancelled }
        return values[0]
    }

    @MainActor private(set) var bbMayPromptAgain = false
    @MainActor private(set) var bbLoginPermit: BBLoginPermit?

    @MainActor func credentials() async throws -> (String, String) {
        bbMayPromptAgain = false
        bbLoginPermit = nil
        do {
            bbLoginPermit = try await BBLoginPreflight.prepare(check: {
                try Task.checkCancellation()
                guard !AuthManager.shared.isAuthenticated else { throw CancellationError() }
            }, choose: { message, options in
                let answer = try await self.ask("login-options", labels: [message] + options)
                guard answer.count == 1, let index = Int(answer[0]), options.indices.contains(index)
                else { throw CancellationError() }
                return index
            })
        } catch var notice as BBLoginNotice {
            notice.check = .failed
            await handleSignInResult(.failure(notice))
            throw CancellationError()
        }
        try bbLoginPermit?.validate()
        let values = try await ask("credentials")
        guard values.count == 2, !values[0].isEmpty, !values[1].isEmpty,
              values[0].utf8.count <= 320, values[1].utf8.count <= 4096 else { throw OperationError.cancelled }
        return (values[0], values[1])
    }

    @MainActor func verificationCode(for request: TwoFactorRequest) async throws -> TwoFactorResponse {
        switch request {
        case .selectDeliveryMethod(_, let phones):
            let allowed = Array(phones.prefix(10))
            var labels = ["Dispositivo de confianza / Trusted device"]
            for (index, _) in allowed.enumerated() {
                labels.append("SMS · " + String(index + 1))
                labels.append("Llamada / Call · " + String(index + 1))
            }
            let values = try await ask("delivery", labels: labels)
            guard let first = values.first, let index = Int(first), labels.indices.contains(index) else { return .cancel }
            if index == 0 { return .requestTrustedDevice }
            let phone = allowed[(index - 1) / 2]
            return index % 2 == 1 ? .requestSMS(phoneID: phone.id) : .requestVoice(phoneID: phone.id)
        case .trustedDevice, .sms, .voice:
            let values = try await ask("code")
            guard let code = values.first, code.count == 6, code.utf8.allSatisfy({ (48...57).contains($0) }) else { return .cancel }
            return .verificationCode(code)
        }
    }

    @MainActor func accountRepair(url: URL, message: String) async -> AccountRepairDecision {
        _ = try? await ask("repair")
        return .cancel
    }
    @MainActor func handleSignInResult(_ result: Result<(ALTAccount, ALTAppleAPISession), Error>) async {
        bbMayPromptAgain = false
        guard case .failure(let error) = result, let notice = error as? BBLoginNotice else { return }
        let reauth = notice.action == .reauthenticate && notice.stage == .apple
        BBAnisetteDiag.log("bloomsign-alert", shown: notice.code)
        let reply = try? await ask(reauth ? "login-reauth" : "login-notice", labels: [notice.message(Locale.preferredLanguages.first ?? "en")])
        bbMayPromptAgain = reauth && reply == ["confirm"]
    }

    @MainActor func resolveTeam(_ teams: [ALTTeam]) async throws -> ALTTeam {
        let values = try await ask("team", labels: teams.map { String($0.name.prefix(128)) })
        guard let first = values.first, let index = Int(first), teams.indices.contains(index) else { throw OperationError.cancelled }
        return teams[index]
    }

    func resolveRevocation(certificates: [ALTX509Certificate], teamType: ALTTeamType) async throws -> RevokeDecision {
        // Never revoke another certificate in the initial native login flow.
        let values = try await ask("certificate", labels: ["Conservar certificados / Keep certificates"])
        guard values.first == "0" else { throw OperationError.cancelled }
        return .keepExisting
    }

    func resolveProvisioningError(_ error: Error) async -> ProvisioningErrorDecision { .cancel }
    func resolveDeviceRegistrationErrors(_ error: Error) async -> ProvisioningErrorDecision { .cancel }
    func resolveResign(mismatchReason: CodeSignValidationReason, context: StandaloneOperationContext) async throws -> Bool {
        _ = try await ask("resign")
        return false
    }
    func warnOutdatedAnisetteServer() async throws -> Bool { false }
    @MainActor func resolvePostAuth() async {}
    @MainActor func showCertificateSkipAcknowledgment() async {}
    @MainActor func showDeviceRegistrationSkipAcknowledgment() async {}
    @MainActor func complete() async {}
}

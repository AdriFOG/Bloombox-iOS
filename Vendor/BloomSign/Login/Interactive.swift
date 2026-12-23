// Appended to SignInOperation. Preserve SideStore's original auth and 2FA callbacks.
private extension SignInOperation {
    func bbCheckLogin() async throws {
        try Task.checkCancellation()
        if self.isCancelled { throw OperationError.cancelled }
        if let native = self.signInHandler as? SignInFlowHandler, !(await native.bbLoginVisible) {
            throw OperationError.cancelled
        }
    }

    func bbAuthenticate(appleID: String, password: String) async throws -> (ALTAccount, ALTAppleAPISession) {
        let selected = UserDefaults.standard.menuAnisetteURL
        let before = await AnisetteConfigManager.shared.loadConfig()
        let initiallyEligible = await BBLoginSync.active(selected)
        func identity() -> String? {
            let manager = AnisetteConfigManager.shared
            return BBLoginIdentity.existing(manager.anisetteIdentifier, manager.anisetteAdiBlob)
        }
        let original = initiallyEligible ? identity() : nil
        var repaired = false
        return try await BBLoginBudget.run(selected: selected, check: {
            try await self.bbCheckLogin()
            if repaired {
                guard await BBLoginSync.active(selected), let original, identity() == original else {
                    throw BBLoginNotice(.sync, nil)
                }
            }
        }, attempt: { trace in
            do {
                return try await self.signIn(appleID: appleID, password: password)
            } catch let failure as BBLoginAttempt.Failure {
                throw failure
            } catch {
                throw Self.bbClassify(error, stage: trace.stage)
            }
        }, repair: {
            guard let original, identity() == original else { return false }
            repaired = try await BBLoginSync.repair(selected, before: before, check: self.bbCheckLogin)
            return repaired
        })
    }

    static func bbClassify(_ error: Error, stage: BBLoginAttempt.Stage) -> Error {
        if let issue = error as? BBLoginNotice { return issue }
        if let failure = error as? BBLoginAttempt.Failure {
            return BBLoginNotice(stage, failure.code, wait: failure.wait)
        }
        if error is CancellationError || (error as? OperationError) == .cancelled { return OperationError.cancelled }
        if let network = error as? URLError {
            if network.code == .cancelled { return OperationError.cancelled }
            return BBLoginNotice(stage, network.errorCode)
        }
        if let server = error as? SideSign.ServerError, case .underlyingError(let code, _) = server {
            return BBLoginNotice(stage, code)
        }
        if let anisette = error as? SideSign.AnisetteError, case .badServerResponse(let status, _) = anisette {
            return BBLoginNotice(stage, status)
        }
        if let portal = error as? DeveloperPortalError {
            switch portal {
            case .userCancelled, .accountRepairRequired: return portal
            case .incorrectCredentials, .appSpecificPasswordRequired: return BBLoginNotice(stage, action: .credentials)
            case .tooManyAttempts: return BBLoginNotice(stage, nil, wait: true)
            case .incorrectVerificationCode: return BBLoginNotice(.verification, -21669)
            case .invalid2FAResponse, .requiresTwoFactorAuthentication: return BBLoginNotice(.verification, nil)
            default: break
            }
        }
        return BBLoginNotice(stage, nil)
    }
}

// Portal queries run after authentication and have no retry budget.
extension SignInOperation {
    static func bbPortal<T>(_ work: () async throws -> T) async throws -> T {
        let trace = BBLoginAttempt(selected: UserDefaults.standard.menuAnisetteURL)
        trace.enter(.portal)
        do {
            return try await BBLoginAttempt.$current.withValue(trace) { try await work() }
        } catch {
            let safe = bbClassify(error, stage: .portal)
            guard let notice = safe as? BBLoginNotice, notice.action != .unknown else { throw error }
            throw notice
        }
    }
}

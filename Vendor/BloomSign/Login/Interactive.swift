// Appended to SignInOperation. Preserve SideStore's original auth and 2FA callbacks.
@MainActor private enum BBEnvironmentRecovery {
    private static var lastAttempt: Date?
    static func reserve() -> Bool {
        let now = Date()
        if let lastAttempt, now.timeIntervalSince(lastAttempt) < 900 { return false }
        lastAttempt = now
        return true
    }
}

private extension SignInOperation {
    func bbCheckLogin() async throws {
        try Task.checkCancellation()
        if self.isCancelled { throw OperationError.cancelled }
        if let native = self.signInHandler as? SignInFlowHandler, !(await native.bbLoginVisible) {
            throw OperationError.cancelled
        }
    }

    @MainActor private var bbPermit: BBLoginPermit? {
        if let native = signInHandler as? SignInFlowHandler { return native.bbLoginPermit }
        return (signInHandler as? BloomSignAuthHandler)?.bbLoginPermit
    }

    func bbAuthenticate(appleID: String, password: String) async throws -> (ALTAccount, ALTAppleAPISession) {
        guard let permit = await bbPermit else { throw CancellationError() }
        try permit.validate()
        let selected = permit.selected
        let before = await AnisetteConfigManager.shared.loadConfig()
        let initiallyEligible = await BBLoginSync.active(selected)
        let manager = AnisetteConfigManager.shared
        // Compare the original in-memory provisioning state only during this submission.
        let initialBlob = initiallyEligible && permit.allowRepair ? manager.anisetteAdiBlob : nil
        func identity() -> String? {
            guard let initialBlob, manager.anisetteAdiBlob == initialBlob else { return nil }
            return BBLoginIdentity.existing(manager.anisetteIdentifier, initialBlob)
        }
        let original = identity()
        var repaired = false
        var recoveredEnvironment = false
        do {
            return try await BBLoginBudget.run(selected: selected, check: {
                try await self.bbCheckLogin()
                try permit.validate()
                if recoveredEnvironment {
                    guard await BBLoginSync.active(selected), BBLoginSync.unlinkedAccount,
                          await manager.loadConfig() == before else { throw BBLoginNotice(.sync, action: .changed) }
                }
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
                repaired = try await BBLoginSync.repair(selected, before: before, check: {
                    try await self.bbCheckLogin()
                    try permit.validate()
                    guard identity() == original else { throw BBLoginNotice(.sync, action: .changed) }
                })
                return repaired
            }, recoverEnvironment: {
                try await self.bbCheckLogin()
                try permit.validate()
                guard permit.allowRepair, await BBLoginSync.active(selected),
                      BBLoginSync.unlinkedAccount, await manager.loadConfig() == before,
                      await BBEnvironmentRecovery.reserve() else { return false }
                recoveredEnvironment = true
                return true
            })
        } catch var notice as BBLoginNotice {
            if recoveredEnvironment { await SideSign.AnisetteDataManager.shared.clearCache() }
            notice.check = notice.stage == .sync ? .failed : (repaired ? .updated : permit.status)
            throw notice
        } catch {
            if recoveredEnvironment { await SideSign.AnisetteDataManager.shared.clearCache() }
            throw error
        }
    }

    static func bbClassify(_ error: Error, stage: BBLoginAttempt.Stage) -> Error {
        if let issue = error as? BBLoginNotice { return issue }
        BBAnisetteDiag.log("classify", error: error, shown: (error as NSError).code)
        if let failure = error as? BBLoginAttempt.Unreadable {
            return BBLoginNotice(stage, action: .response, status: failure.status)
        }
        if let failure = error as? BBLoginAttempt.Failure {
            return BBLoginNotice.transport(stage, failure)
        }
        if error is CancellationError { return OperationError.cancelled }
        if let network = error as? URLError {
            if network.code == .cancelled { return OperationError.cancelled }
            return BBLoginNotice(stage, network.errorCode)
        }
        if let server = error as? SideSign.ServerError {
            if case .underlyingError(let code, _) = server { return BBLoginNotice(stage, code) }
            return BBLoginNotice(stage, action: .response)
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
            guard let notice = safe as? BBLoginNotice, notice.action != .unknown || notice.code != nil else { throw error }
            throw notice
        }
    }
}

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main struct LoginChecks {
    static func main() async throws {
        try await verify()
        try await verifyPreflight()
        try await verifySelect()
        try await verifyDelivery()
    }

    static func verify() async throws {
        let ud = UserDefaults.standard
        let selected = ud.menuAnisetteURL
        let cache = SideSign.AnisetteDataManager.shared
        let manager = AnisetteConfigManager.shared
        let before = await manager.loadConfig()
        let sample = UUID().uuidString
        precondition(BBLoginIdentity.existing(nil, "AQ==") == nil)
        precondition(BBLoginIdentity.existing("unknown", "AQ==") == nil)
        precondition(BBLoginIdentity.existing(sample, nil) == nil)
        precondition(BBLoginIdentity.existing(sample, "") == nil)
        precondition(BBLoginIdentity.existing(sample, "AQ==") == sample)
        let raw = Data(#"{"client_info":"public","user_agent":"agent","deviceUniqueIdentifier":"reject","token":"reject","X-Apple-I-MD-LU":"reject"}"#.utf8)
        let incoming = BBPublicClient.decode(raw)!
        precondition(incoming == BBPublicClient(client: "public", agent: "agent", xcode: nil))
        let mac = "<MacBookPro18,3> <macOS;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
        let macFixed = "<MacBookPro18,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
        let already = "<MacBookPro18,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
        let plain = "public-client-without-os-token"
        precondition(BBClientInfo.normalize(mac) == macFixed)
        precondition(BBClientInfo.normalize(already) == already)
        precondition(BBClientInfo.normalize(plain) == plain)
        precondition(BBClientInfo.normalize("") == "")
        let sierra = "<MacBookPro13,3> <Mac OS X;10.12.6;16G29> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
        let sierraMacOS = "<MacBookPro13,3> <macOS;10.12.6;16G29> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
        precondition(BBClientInfo.isStaleSierra(sierra) && BBClientInfo.isStaleSierra(sierraMacOS))
        precondition(BBClientInfo.appleClientInfo(sierra) == BBClientInfo.coherentClientInfo)
        precondition(BBClientInfo.appleClientInfo(sierraMacOS) == BBClientInfo.coherentClientInfo)
        precondition(BBClientInfo.appleClientInfo(macFixed) == macFixed)
        precondition(BBClientInfo.appleUserAgent("akd/1.0 CFNetwork/811.5.4 Darwin/16.7.0") == BBClientInfo.coherentUserAgent)
        precondition(BBClientInfo.appleUserAgent(BBClientInfo.coherentUserAgent) == BBClientInfo.coherentUserAgent)
        for key in ["client_info", "clientInfo", "X-Mme-Client-Info"] {
            let announced = BBPublicClient.decode(Data("{\"\(key)\":\"\(mac)\",\"user_agent\":\"agent\"}".utf8))!
            precondition(announced.client == macFixed)
            let kept = BBPublicClient.decode(Data("{\"\(key)\":\"\(already)\",\"user_agent\":\"agent\"}".utf8))!
            precondition(kept.client == already)
            let untouched = BBPublicClient.decode(Data("{\"\(key)\":\"\(plain)\",\"user_agent\":\"agent\"}".utf8))!
            precondition(untouched.client == plain)
        }
        // Config/default path uses the same normalizer as makeRequestHeaders.
        precondition(BBClientInfo.normalize(mac) == macFixed && BBClientInfo.normalize(already) == already &&
                     BBClientInfo.normalize(plain) == plain)
        for bad in [#"{}"#, #"{"client_info":"a"}"#, #"{"client_info":"a\nb","user_agent":"agent"}"#,
                    #"{"client_info":42,"user_agent":"agent"}"#,
                    #"{"client_info":"a","clientInfo":"b","userAgent":"c"}"#, String(repeating: "x", count: 32769)] {
            precondition(BBPublicClient.decode(Data(bad.utf8)) == nil)
        }
        for bad in [selected + ".evil.test", selected + "@evil.test", selected + "/path", "http://new.ani.sidestore.io", "https://other.test"] {
            precondition(!BBPublicClient.trusted(bad))
        }
        typealias Issue = BBLoginNotice
        let serverError = SideSign.ServerError.underlyingError(-22441, "503")
        let issue = SignInOperation.bbClassify(serverError, stage: .apple) as? Issue
        precondition(issue?.code == -22441 && issue?.message("en").contains("503") == false)
        precondition(SignInOperation.bbClassify(URLError(.cancelled), stage: .apple) is CancellationError)
        precondition(SignInOperation.bbClassify(OperationError.cancelled, stage: .apple) is CancellationError)
        precondition(SignInOperation.bbClassify(CancellationError(), stage: .verification) is CancellationError)
        let credential = SignInOperation.bbClassify(DeveloperPortalError.incorrectCredentials, stage: .apple) as? Issue
        precondition(credential?.action == .credentials)
        let gateway = SideSign.AnisetteError.badServerResponse(502, "ignored")
        let rejected = SignInOperation.bbClassify(gateway, stage: .anisette) as? Issue
        precondition(rejected?.action == .sync && rejected?.stage == .anisette)
        let twoFactor = SignInOperation.bbClassify(DeveloperPortalError.tooManyAttempts, stage: .verification) as? Issue
        precondition(twoFactor?.action == .wait && twoFactor?.stage == .verification)
        var portalCalls = 0
        do {
            let _: Void = try await SignInOperation.bbPortal {
                portalCalls += 1
                throw SideSign.ServerError.underlyingError(1100, "ignored")
            }
            preconditionFailure("unexpected portal success")
        } catch let notice as Issue {
            precondition(notice.stage == .portal && notice.action == .reauthenticate && portalCalls == 1)
        }
        for (code, action) in [(401, Issue.Action.denied), (403, .denied), (1100, .reauthenticate),
                               (-1001, .timeout), (-1009, .offline), (429, .wait), (-22411, .wait),
                               (-20102, .wait), (-21668, .wait), (-22406, .credentials), (-21669, .code)] {
            let issue = Issue(.apple, code)
            precondition(issue.action == action)
            precondition(Set(["es", "en", "pt-BR"].map { issue.message($0) }).count == 3)
        }
        for code in [502, 503, -80045, -22441, -45063, -45061] {
            precondition(Issue(.apple, code).action == .sync)
            precondition(Issue(.verification, code).action != .sync)
            precondition(Issue(.portal, code).action != .sync)
        }
        // The SRP exchanges identify the real app and no other requests change.
        for operation in ["init", "complete", "apptokens", "", "verify"] {
            var request = URLRequest(url: URL(string: "https://example.invalid/grandslam")!)
            request.setValue("close", forHTTPHeaderField: "Connection")
            BBLoginClientIdentity.apply(to: &request, operation: operation, bundleIdentifier: "org.example.bloom-signed")
            let named = operation == "init" || operation == "complete"
            precondition(request.value(forHTTPHeaderField: "X-Apple-Client-App-Name") == (named ? "BloomBox" : nil))
            precondition(request.value(forHTTPHeaderField: "X-Apple-I-Client-Bundle-Id") == (named ? "org.example.bloom-signed" : nil))
            precondition(request.value(forHTTPHeaderField: "Connection") == "close")
        }
        for bundle in [nil, "", "bad\r\nheader", "invalid/id"] as [String?] {
            var request = URLRequest(url: URL(string: "https://example.invalid/grandslam")!)
            BBLoginClientIdentity.apply(to: &request, operation: "init", bundleIdentifier: bundle)
            precondition(request.value(forHTTPHeaderField: "X-Apple-Client-App-Name") == "BloomBox")
            precondition(request.value(forHTTPHeaderField: "X-Apple-I-Client-Bundle-Id") == nil)
        }
        precondition(Issue(.apple, -20970).action == .accountRejected)
        precondition(Issue(.verification, -20970).action == .unknown)
        precondition(Set(["es", "en", "pt-BR"].map { Issue(.apple, -20970).message($0) }).count == 3)
        let serverURL = URL(string: selected + "/v3/get_headers")!
        func http(_ code: Int, _ headers: [String: String] = [:]) -> HTTPURLResponse {
            HTTPURLResponse(url: serverURL, statusCode: code, httpVersion: nil, headerFields: headers)!
        }
        func simulate(_ expected: Int, _ repairs: Int, changed: Bool = true,
                      address: String? = nil, cancel: Bool = false,
                      fail: (BBLoginAttempt) throws -> Void) async {
            var tries = 0, syncs = 0
            do {
                let _: Void = try await BBLoginBudget.run(selected: address ?? selected, check: {
                    if cancel && syncs == 1 { throw CancellationError() }
                }, attempt: { trace in
                    precondition(BBLoginAttempt.current === trace)
                    tries += 1
                    try fail(trace)
                    throw URLError(.badServerResponse)
                }, repair: { syncs += 1; return changed })
                preconditionFailure("unexpected success")
            } catch {
                precondition(tries == expected && syncs == repairs)
                precondition(BBLoginAttempt.current == nil)
            }
        }
        for code in [503, 502] {
            await simulate(2, 1) { try $0.check(http(code), metadata: true) }
            await simulate(1, 1, changed: false) { try $0.check(http(code), metadata: true) }
            await simulate(1, 1, cancel: true) { try $0.check(http(code), metadata: true) }
            await simulate(1, 0, address: "https://untrusted.test") { try $0.check(http(code), metadata: true) }
            await simulate(1, 0) { try $0.check(http(code)) }
            for hold in ["120", "Wed, 21 Oct 2037 07:28:00 GMT", "invalid"] {
                await simulate(1, 0) { try $0.check(http(code, ["Retry-After": hold]), metadata: true) }
            }
        }
        for code in [429, 401, 403] { await simulate(1, 0) { try $0.check(http(code), metadata: true) } }
        for code in [-80045, -22441, -45063, -45061] {
            await simulate(2, 1) { $0.enter(.apple); try $0.rejection(code, operation: "init", status: [:], body: [:], http: 200) }
            await simulate(1, 0) { $0.enter(.apple); try $0.rejection(code, operation: "complete", status: [:], body: [:], http: 200) }
            await simulate(1, 0) { $0.enter(.apple); try $0.rejection(code, operation: "init", status: ["hsc":409], body: [:], http: 200) }
            await simulate(1, 0) { $0.enter(.verification); $0.enter(.apple); try $0.rejection(code, operation: "init", status: [:], body: [:], http: 200) }
        }
        for code in [-22411, -20102, -21668, -22406, 401, 403, 429, 1100] {
            await simulate(1, 0) { $0.enter(.apple); try $0.rejection(code, operation: "init", status: [:], body: [:], http: 200) }
        }
        for operation in ["init", "complete", "apptokens"] {
            await simulate(1, 0) { $0.enter(.apple); try $0.rejection(-20970, operation: operation, status: [:], body: [:], http: 200) }
        }
        await simulate(1, 0) { $0.enter(.verification); try $0.rejection(-20970, operation: "init", status: [:], body: [:], http: 200) }
        // Provisioning serial, serial class, UA product token, GrandSlam UA matching (SideSign 7167e5d / 1127a43).
        precondition(BBLoginSerial.setUpSerial == "C02000010000")
        precondition(BBLoginSerial.setUpSerial != "C02000000000")
        precondition(BBLoginSerial.setUpSerial.count == 12 && Array(BBLoginSerial.setUpSerial)[3] == "0")
        precondition(BBLoginSerial.serialClass(nil) == "zero")
        precondition(BBLoginSerial.serialClass("") == "zero")
        precondition(BBLoginSerial.serialClass("0") == "zero")
        precondition(BBLoginSerial.serialClass("C02000010000") == "C0200001")
        precondition(BBLoginSerial.serialClass("C02000000000") == "custom")
        precondition(BBLoginSerial.serialClass("C02XYZ123456") == "custom")
        // Sign-in serial follows the serial the identity was made with (LiveContainer#1857).
        precondition(BBLoginSerial.appleSerial(current: "0", provisionedNow: true, reusedMarkedIdentity: false, customSerial: nil) == "C02000010000")
        precondition(BBLoginSerial.appleSerial(current: "0", provisionedNow: false, reusedMarkedIdentity: true, customSerial: nil) == "C02000010000")
        precondition(BBLoginSerial.appleSerial(current: "0", provisionedNow: false, reusedMarkedIdentity: false, customSerial: nil) == "0")
        precondition(BBLoginSerial.appleSerial(current: "C02HANDSET01", provisionedNow: true, reusedMarkedIdentity: false, customSerial: "C02HANDSET01") == "C02HANDSET01")
        precondition(BBLoginSerial.appleSerial(current: "0", provisionedNow: false, reusedMarkedIdentity: true, customSerial: "") == "C02000010000")
        precondition(BBClientInfo.userAgentProduct("AuthKit/1 (Macintosh; OS X 26.6) (com.apple.akd/1.0)") == "AuthKit/1")
        precondition(BBClientInfo.userAgentProduct("akd/1.0 CFNetwork/808.1.4") == "akd/1.0")
        precondition(BBClientInfo.userAgentProduct(nil) == "-")
        precondition(BBClientInfo.userAgentProduct("   ") == "-")
        let logLine = BBAnisetteDiag.clientInfoLine(kind: "gsa init", clientInfo: macFixed, status: 200,
                                                    serial: "C02000010000", userAgent: "AuthKit/1 (Macintosh; OS X 26.6) (com.apple.akd/1.0)")
        precondition(logLine.contains("serial=C0200001") && logLine.contains("ua=AuthKit/1") && logLine.contains("status=200"))
        precondition(!logLine.contains("C02000010000") && !logLine.contains("Macintosh"))
        let customLogLine = BBAnisetteDiag.clientInfoLine(kind: "gsa init", clientInfo: macFixed, status: 200,
                                                          serial: "C02SECRET999", userAgent: "Xcode/26.0 (extra)")
        precondition(customLogLine.contains("serial=custom") && !customLogLine.contains("C02SECRET999") && customLogLine.contains("ua=Xcode/26.0"))
        let defaultGsaUA = "AuthKit/1 (Macintosh; OS X 26.6) (com.apple.dt.Xcode/26.0)"
        let akdUA = "AuthKit/1 (Macintosh; OS X 26.6) (com.apple.akd/1.0)"
        precondition(BBLoginClientIdentity.grandSlamUserAgent(configured: defaultGsaUA, defaultUserAgent: defaultGsaUA, anisetteUserAgent: akdUA) == akdUA)
        precondition(BBLoginClientIdentity.grandSlamUserAgent(configured: "CustomUA/1.0", defaultUserAgent: defaultGsaUA, anisetteUserAgent: akdUA) == "CustomUA/1.0")
        precondition(BBLoginClientIdentity.grandSlamUserAgent(configured: defaultGsaUA, defaultUserAgent: defaultGsaUA, anisetteUserAgent: "") == defaultGsaUA)
        precondition(BBLoginClientIdentity.grandSlamUserAgent(configured: defaultGsaUA, defaultUserAgent: defaultGsaUA, anisetteUserAgent: "akd/1.0 CFNetwork/811.5.4 Darwin/16.7.0") == BBClientInfo.coherentUserAgent)
        // Reused saved identity getting -20970 during GrandSlam init recovers once with a fresh identity (SideSign 1127a43).
        func saved20970(_ operation: String, stage: BBLoginAttempt.Stage = .apple,
                        reusedSaved: Bool = true, fields: [String: any Sendable] = [:],
                        secondFails: Bool = true, expected: Int, expectedRecovery: Int) async {
            var calls = 0, recoveries = 0
            do {
                let value: Int = try await BBLoginBudget.run(selected: selected, check: {}, attempt: { trace in
                    calls += 1
                    trace.noteSavedIdentity(reusedSaved)
                    precondition((trace.recoveryIdentifier != nil) == (calls == 2))
                    precondition(trace.reusedSavedIdentity == (reusedSaved && calls == 1))
                    trace.enter(stage)
                    if calls == 1 || secondFails {
                        try trace.rejection(-20970, operation: operation, status: fields, body: [:], http: 200)
                        throw URLError(.badServerResponse)
                    }
                    return 7
                }, repair: { preconditionFailure("metadata repair chosen for -20970") },
                   recoverEnvironment: { recoveries += 1; return true })
                precondition(!secondFails && value == 7 && calls == expected && recoveries == expectedRecovery)
            } catch {
                precondition(secondFails && calls == expected && recoveries == expectedRecovery)
            }
        }
        await saved20970("init", secondFails: false, expected: 2, expectedRecovery: 1)
        await saved20970("init", secondFails: true, expected: 2, expectedRecovery: 1)
        await saved20970("init", reusedSaved: false, expected: 1, expectedRecovery: 0)
        await saved20970("complete", expected: 1, expectedRecovery: 0)
        await saved20970("apptokens", expected: 1, expectedRecovery: 0)
        await saved20970("init", stage: .verification, expected: 1, expectedRecovery: 0)
        await saved20970("init", fields: ["hsc": 429], expected: 1, expectedRecovery: 0)
        await simulate(1, 0) { _ in throw URLError(.timedOut) }
        await simulate(1, 0) { _ in throw URLError(.notConnectedToInternet) }
        await simulate(1, 0) { _ in throw CancellationError() }
        // -29004 is eligible only for an explicit, unambiguous init rejection.
        precondition(Issue(.apple, -29004).action == .environmentMismatch)
        precondition(Issue(.verification, -29004).action == .unknown)
        precondition(Set(["es", "en", "pt-BR"].map { Issue(.apple, -29004).message($0) }).count == 3)
        func mismatch(_ operation: String, stage: BBLoginAttempt.Stage = .apple,
                      fields: [String: any Sendable] = [:], body: [String: any Sendable] = [:],
                      status: Int = 200, eligible: Bool = true,
                      expected: Int, expectedRecovery: Int) async {
            var calls = 0, recoveries = 0
            do {
                let _: Void = try await BBLoginBudget.run(selected: selected, check: {}, attempt: { trace in
                    calls += 1
                    precondition((trace.recoveryIdentifier != nil) == (calls == 2))
                    trace.enter(stage)
                    try trace.rejection(-29004, operation: operation, status: fields, body: body, http: status)
                    throw URLError(.badServerResponse)
                }, repair: { preconditionFailure("metadata repair chosen for mismatch") },
                   recoverEnvironment: { recoveries += 1; return eligible })
                preconditionFailure("unexpected success")
            } catch {
                precondition(calls == expected && recoveries == expectedRecovery)
            }
        }
        await mismatch("init", expected: 2, expectedRecovery: 1)
        await mismatch("init", eligible: false, expected: 1, expectedRecovery: 1)
        await mismatch("complete", expected: 1, expectedRecovery: 0)
        await mismatch("init", stage: .verification, expected: 1, expectedRecovery: 0)
        await mismatch("init", stage: .account, expected: 1, expectedRecovery: 0)
        await mismatch("init", fields: ["hsc": 429], expected: 1, expectedRecovery: 0)
        await mismatch("init", fields: ["au": "challenge"], expected: 1, expectedRecovery: 0)
        await mismatch("init", body: ["spd": Data([1])], expected: 1, expectedRecovery: 0)
        await mismatch("init", status: 503, expected: 1, expectedRecovery: 0)

        let oldID = UUID().uuidString
        let oldBlob = "AQ=="
        manager.anisetteIdentifier = oldID
        manager.anisetteAdiBlob = oldBlob
        let temporary = BBLoginAttempt(selected: selected, recoverEnvironment: true)
        let configSnapshot = try await manager.bbRecoveryConfigSnapshot()
        try temporary.stageRecovery(blob: Data([2]), previousIdentifier: oldID,
                                    previousBlob: oldBlob, configSnapshot: configSnapshot)
        let enrollment = temporary.recoveryEnrollment()!
        precondition(manager.anisetteIdentifier == oldID && manager.anisetteAdiBlob == oldBlob)
        AuthManager.shared.hasStoredXcodeToken = true
        let deniedEnrollment = await manager.bbCommitEnrollment(enrollment, selected: selected)
        precondition(!deniedEnrollment && manager.anisetteIdentifier == oldID && manager.anisetteAdiBlob == oldBlob)
        AuthManager.shared.hasStoredXcodeToken = false
        manager.anisetteAdiBlob = "Aw=="
        let staleEnrollment = await manager.bbCommitEnrollment(enrollment, selected: selected)
        precondition(!staleEnrollment && manager.anisetteIdentifier == oldID && manager.anisetteAdiBlob == "Aw==")
        manager.anisetteAdiBlob = oldBlob
        let committedEnrollment = await manager.bbCommitEnrollment(enrollment, selected: selected)
        precondition(committedEnrollment && manager.anisetteIdentifier == enrollment.identifier.uuidString &&
                     manager.anisetteAdiBlob == "Ag==")
        manager.anisetteIdentifier = nil
        manager.anisetteAdiBlob = nil
        print("PASS: one guarded -29004 recovery; preserve account, reject challenge/limit and stale state")
        print("PASS: typed stages, ES/EN/PT, limits, Retry-After, cancellation, ambiguous results and 2FA")
        func sync() async throws -> Bool {
            try await BBLoginSync.repair(selected, before: before, check: {}, download: { url in
                precondition(url.absoluteString == selected + "/v3/client_info")
                return incoming
            })
        }
        ud.useOnDeviceAnisette = true
        var changed = try await sync()
        precondition(!changed)
        ud.useOnDeviceAnisette = false
        ud.isAnisetteOfflineMode = true
        changed = try await sync()
        precondition(!changed)
        ud.isAnisetteOfflineMode = false
        AuthManager.shared.isAuthenticated = true
        changed = try await sync()
        precondition(!changed)
        AuthManager.shared.isAuthenticated = false
        await AnisetteServersManager.shared.setVisible(false)
        changed = try await sync()
        precondition(!changed)
        await AnisetteServersManager.shared.setVisible(true)
        changed = try await BBLoginSync.repair(selected, before: before, check: {}, download: { _ in
            ud.menuAnisetteURL = "https://mac-ani.jkcoxson.com"
            return incoming
        })
        precondition(!changed)
        ud.menuAnisetteURL = selected
        do {
            _ = try await BBLoginSync.repair(selected, before: before, check: {}, download: { _ in
                throw URLError(.timedOut)
            })
            preconditionFailure("timeout ignored")
        } catch let notice as Issue { precondition(notice.stage == .sync && notice.action == .timeout) }
        var checking = 0
        do {
            _ = try await BBLoginSync.repair(selected, before: before, check: {
                checking += 1
                if checking > 1 { throw CancellationError() }
            }, download: { _ in incoming })
            preconditionFailure("dismissal ignored")
        } catch is CancellationError {}
        let unchanged = await manager.loadConfig()
        precondition(unchanged == before)
        await manager.setWrites(false)
        changed = try await sync()
        precondition(!changed)
        await manager.setWrites(true)
        var attempts = 0
        let result = try await BBLoginBudget.run(selected: selected, check: {}, attempt: { trace in
            attempts += 1
            if attempts == 1 { try trace.check(http(503), metadata: true) }
            return 42
        }, repair: sync)
        let after = await manager.loadConfig()
        precondition(result == 42 && attempts == 2 && after.clientInfo == "public" && after.userAgent == "agent")
        precondition(after.customDeviceID == before.customDeviceID && after.customLocalUserID == before.customLocalUserID)
        precondition(after.customXcodeVersion == before.customXcodeVersion)
        changed = try await sync()
        precondition(!changed)
        changed = try await BBLoginSync.repair(selected, before: after, check: {}, download: { _ in incoming })
        let clears = await cache.cleared
        precondition(!changed && clears == 1)
        print("PASS: trusted sync, hidden/offline/active account, races, failed write, no-op, readback and single successful replay")
    }
}

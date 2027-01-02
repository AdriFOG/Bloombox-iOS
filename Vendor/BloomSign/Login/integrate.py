#!/usr/bin/env python3
"""Apply BloomBox's login-only overlay in the disposable pinned engine build tree."""
from pathlib import Path
import subprocess
import sys

here = Path(__file__).resolve().parent
engine = Path(sys.argv[1])
sign = engine / "Dependencies/SideSign"
changes = {}

def verify(repo, revision):
    if subprocess.check_output(["git", "-C", str(repo), "rev-parse", "HEAD"], text=True).strip() != revision:
        raise SystemExit("Unexpected base for " + str(repo))

verify(engine, "044bd72ad4eb270c3900bd04dc6f508d0ac474db")
verify(sign, "752d1ef602aa792a432ffa1e71646dc1ecf7363c")

def edit(path, old, new, count=1):
    source = changes.get(path, path.read_text())
    if source.count(old) != count:
        raise SystemExit(f"Unexpected source in {path.name}: {old[:55]}")
    changes[path] = source.replace(old, new)

def append(path, name):
    source = changes.get(path, path.read_text())
    changes[path] = source + "\n" + (here / name).read_text()

core = engine / "SideStore/Core"
operation = core / "Operations/StandaloneOperations/SignInOperation.swift"
provider = core / "Anisette/AnisetteProvider.swift"
flow = engine / "SideStore/Handlers/SignInFlowHandler.swift"
screen = engine / "AltStore/Authentication/AuthenticationViewController.swift"
auth = sign / "Sources/DeveloperPortal/Authentication.swift"
remote = sign / "Sources/Anisette/RemoteAnisetteDataProvider.swift"
logging = sign / "Sources/Logging.swift"

# SideSign normally drops Retry-After and falls through from v3 to v1 even on
# 429 and transport errors. Limit this behavior change to interactive sign-in.
append(logging, "Transport.swift")
for function in ["verboseLog", "debugLog"]:
    opening = f"public func {function}(_ text: @autoclosure () -> String) {{"
    edit(logging, opening, opening + "\n    guard BBLoginAttempt.current == nil else { return }")

edit(remote, "if let (data, response) = try? await URLSession.shared.data(for: postReq),", """let reply: (Data, URLResponse)?
                if let attempt = BBLoginAttempt.current {
                    attempt.noteRequest(postReq.url)
                    let result: (Data, URLResponse)
                    do {
                        result = try await URLSession.shared.data(for: postReq, delegate: BBLoginNoRedirect())
                    } catch {
                        BBAnisetteDiag.log("anisette-v3", error: error, shown: (error as NSError).code,
                                           url: BBAnisetteDiag.sanitize(postReq.url))
                        throw error
                    }
                    let http = result.1 as? HTTPURLResponse
                    try attempt.check(http, metadata: true)
                    // A legacy server may not implement v3. Never fall back on
                    // an ambiguous body, gateway error or transport failure.
                    if let http, ![404, 405].contains(http.statusCode) {
                        guard http.isSuccess,
                              (try? JSONSerialization.jsonObject(with: result.0) as? [String: String]) != nil
                        else {
                            BBAnisetteDiag.log("anisette-v3-unreadable", shown: -1011,
                                               url: BBAnisetteDiag.sanitize(postReq.url), status: http.statusCode)
                            throw URLError(.badServerResponse)
                        }
                    }
                    reply = result
                } else {
                    reply = try? await URLSession.shared.data(for: postReq)
                }
                if let (data, response) = reply,""")
edit(remote, "let (data, response) = try await URLSession.shared.data(for: request)",
     """BBLoginAttempt.current?.noteRequest(request.url)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request,
                delegate: BBLoginAttempt.current == nil ? nil : BBLoginNoRedirect())
        } catch {
            BBAnisetteDiag.log("anisette-v1", error: error, shown: (error as NSError).code,
                               url: BBAnisetteDiag.sanitize(request.url))
            throw error
        }
        BBLoginAttempt.current?.noteHTTP(response as? HTTPURLResponse)""")
edit(remote, "guard let httpResp = response as? HTTPURLResponse, httpResp.isSuccess else {",
     """try BBLoginAttempt.current?.check(response as? HTTPURLResponse)
        guard let httpResp = response as? HTTPURLResponse, httpResp.isSuccess else {""")
edit(sign / "Sources/DeveloperPortal/DeveloperPortalAPI.swift", "let statusCode = httpResponse?.statusCode ?? 0",
     "let statusCode = httpResponse?.statusCode ?? 0\n        try BBLoginAttempt.current?.check(httpResponse, data: data)", count=2)
# SideInstaller 2.7.1 identified a missing client name in the SRP requests.
# Use the actual BloomBox host identity, not that of another app.
edit(sign / "Sources/Constants.swift",
     "public static let defaultClientInfo     = AnisetteConstants.defaultClientInfo",
     'public static let defaultClientInfo     = "<MacBookPro18,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"')
edit(auth, '"User-Agent": h.grandSlam.userAgent,',
     '"User-Agent": BBLoginClientIdentity.grandSlamUserAgent(configured: h.grandSlam.userAgent, defaultUserAgent: Constants.GrandSlam.userAgent, anisetteUserAgent: anisetteData.userAgent),')
edit(auth, """        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }

        if let allHeaders = request.allHTTPHeaderFields {""",
     """        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        BBLoginClientIdentity.apply(to: &request, operation: requestParameters["o"] as? String,
                                    bundleIdentifier: Bundle.main.bundleIdentifier)

        if let allHeaders = request.allHTTPHeaderFields {""")
edit(auth, "let account = try await fetchAccount(session: session)",
     "BBLoginAttempt.current?.enter(.portal)\n        let account = try await fetchAccount(session: session)")
edit(auth, "let statusCode = httpResponse?.statusCode ?? 0",
     """let statusCode = httpResponse?.statusCode ?? 0
        try BBLoginAttempt.current?.check(httpResponse, data: data)""")
edit(auth, 'let errorDesc = status["em"] as? String', '''try BBLoginAttempt.current?.rejection(errorCode, operation: requestParameters["o"] as? String,
                                                   status: status, body: dictionary, http: statusCode)
            let errorDesc = status["em"] as? String''')
for variable in ["httpResponse", "verifyHttpResponse"]:
    marker = f"= {variable}?.safeStatusCode ?? 0"
    body = "verifyData" if variable == "verifyHttpResponse" else "data"
    edit(auth, marker, marker + f"\n        try BBLoginAttempt.current?.check({variable}, data: {body})", count=2)

# Apple has answered a client info spelled "<macOS;" with HTTP 503 since November 2026.
# Send "<Mac OS X;" instead, including for defaults and values saved earlier. Nothing stored is rewritten.
edit(core / "Anisette/AnisetteConfigManager.swift",
     "$0.clientInfo = config.clientInfo.isEmpty ? AppConstants.Anisette.defaultClientInfo : config.clientInfo",
     "$0.clientInfo = BBClientInfo.normalize(config.clientInfo.isEmpty ? AppConstants.Anisette.defaultClientInfo : config.clientInfo)")
# Last-mile normalize: anisette assembly, GSA, 2FA and portal all send this value to Apple.
# Remote v3/v1 JSON may include X-Mme-Client-Info, but AnisetteDataResponse keeps only MD and MD-M.
edit(sign / "Sources/Anisette/AnisetteDataManager.swift",
     "let clientInfo = headers?.clientInfo ?? Constants.Anisette.defaultClientInfo",
     "let clientInfo = BBClientInfo.normalize(headers?.clientInfo ?? Constants.Anisette.defaultClientInfo)")
edit(sign / "Sources/Anisette/AnisetteDataManager.swift",
     "clientInfo: dictionary[Constants.Anisette.Headers.clientInfo]!,",
     "clientInfo: BBClientInfo.normalize(dictionary[Constants.Anisette.Headers.clientInfo]!),")
edit(sign / "Sources/Anisette/AnisetteDataManager.swift",
     """            let (rawHeaders, newBlob) = try await client.getAnisetteData(
                identifier: identifier,
                storage: .memory(existingBlob: existingAdiBlob),
                headers: headers
            )""",
     """            var requestHeaders = headers
            if let value = requestHeaders?.clientInfo {
                requestHeaders?.clientInfo = BBClientInfo.normalize(value)
            }
            let (rawHeaders, newBlob) = try await client.getAnisetteData(
                identifier: identifier,
                storage: .memory(existingBlob: existingAdiBlob),
                headers: requestHeaders
            )""")
edit(sign / "Sources/Anisette/AnisetteDataManager.swift",
     "let anisetteData = try Self.validateAndCreateAnisetteData(from: rawHeaders)",
     """let anisetteData = try Self.validateAndCreateAnisetteData(from: rawHeaders)
            BBAnisetteDiag.logClientInfo(kind: "anisette assembled", clientInfo: anisetteData.clientInfo, status: nil,
                                         serial: requestHeaders?.serialNumber ?? anisetteData.serialNumber,
                                         userAgent: anisetteData.userAgent)""")
edit(engine / "SideStore/Views/Settings/Advanced/Anisette/AnisetteDataView.swift",
     "import SwiftUI\nimport UniformTypeIdentifiers",
     "import SwiftUI\nimport UniformTypeIdentifiers\nimport SideSign")
edit(engine / "SideStore/Views/Settings/Advanced/Anisette/AnisetteDataView.swift",
     "            clientInfo = val",
     "            clientInfo = BBClientInfo.normalize(val)")
edit(engine / "SideStore/Views/Settings/Advanced/Anisette/AnisetteDataView.swift",
     "            clientInfo: clientInfo,",
     "            clientInfo: BBClientInfo.normalize(clientInfo),")
edit(remote, "return try AnisetteDataResponse(from: json)",
     """BBAnisetteDiag.logClientInfo(kind: "anisette get_headers",
                                           clientInfo: BBClientInfo.normalize(json["X-Mme-Client-Info"] ?? json["X-MMe-Client-Info"] ?? json["client_info"] ?? json["clientInfo"] ?? ""),
                                           status: (response as? HTTPURLResponse)?.statusCode,
                                           serial: json["X-Apple-I-SRL-NO"],
                                           userAgent: json["User-Agent"])
                    return try AnisetteDataResponse(from: json)""", count=2)
edit(auth, '"X-MMe-Client-Info": anisetteData.clientInfo,',
     '"X-MMe-Client-Info": BBClientInfo.appleClientInfo(anisetteData.clientInfo),')
edit(auth, '"X-MMe-Client-Info": a.clientInfo,',
     '"X-MMe-Client-Info": BBClientInfo.appleClientInfo(a.clientInfo),')
edit(auth, """        let statusCode = httpResponse?.statusCode ?? 0
        try BBLoginAttempt.current?.check(httpResponse, data: data)""",
     """        let statusCode = httpResponse?.statusCode ?? 0
        try BBLoginAttempt.current?.check(httpResponse, data: data)
        BBAnisetteDiag.logClientInfo(kind: "gsa " + (requestParameters["o"] as? String ?? "request"),
                                     clientInfo: request.value(forHTTPHeaderField: "X-MMe-Client-Info"),
                                     status: statusCode,
                                     serial: anisetteData.serialNumber,
                                     userAgent: request.value(forHTTPHeaderField: "User-Agent"))
        if statusCode == HTTPStatusCodes.serviceUnavailable || statusCode == HTTPStatusCodes.tooManyRequests {
            debugLog("[SideSign] Auth endpoint refused the request (HTTP \\(statusCode))")
            throw ServerError.underlyingError(code: statusCode, message: HTTPStatusCodes.localizedDescription(for: statusCode))
        }""")
edit(auth, """        let statusCode = httpResponse?.safeStatusCode ?? 0
        try BBLoginAttempt.current?.check(httpResponse, data: data)""",
     """        let statusCode = httpResponse?.safeStatusCode ?? 0
        try BBLoginAttempt.current?.check(httpResponse, data: data)
        BBAnisetteDiag.logClientInfo(kind: "gsa 2fa",
                                     clientInfo: request.value(forHTTPHeaderField: "X-MMe-Client-Info"),
                                     status: statusCode,
                                     serial: request.value(forHTTPHeaderField: "X-Apple-I-SRL-NO"),
                                     userAgent: request.value(forHTTPHeaderField: "User-Agent"))""", count=2)
edit(auth, """        let verifyStatusCode = verifyHttpResponse?.safeStatusCode ?? 0
        try BBLoginAttempt.current?.check(verifyHttpResponse, data: verifyData)""",
     """        let verifyStatusCode = verifyHttpResponse?.safeStatusCode ?? 0
        try BBLoginAttempt.current?.check(verifyHttpResponse, data: verifyData)
        BBAnisetteDiag.logClientInfo(kind: "gsa 2fa verify",
                                     clientInfo: verifyRequest.value(forHTTPHeaderField: "X-MMe-Client-Info"),
                                     status: verifyStatusCode,
                                     serial: verifyRequest.value(forHTTPHeaderField: "X-Apple-I-SRL-NO"),
                                     userAgent: verifyRequest.value(forHTTPHeaderField: "User-Agent"))""", count=2)
portal = sign / "Sources/DeveloperPortal/DeveloperPortalAPI.swift"
edit(portal, '"X-MMe-Client-Info": a.clientInfo,',
     '"X-MMe-Client-Info": BBClientInfo.appleClientInfo(a.clientInfo),')
edit(portal, 'headers["X-MMe-Client-Info"] = a.clientInfo',
     'headers["X-MMe-Client-Info"] = BBClientInfo.appleClientInfo(a.clientInfo)')
edit(portal, """        let statusCode = httpResponse?.statusCode ?? 0
        try BBLoginAttempt.current?.check(httpResponse, data: data)""",
     """        let statusCode = httpResponse?.statusCode ?? 0
        try BBLoginAttempt.current?.check(httpResponse, data: data)
        BBAnisetteDiag.logClientInfo(kind: "portal",
                                     clientInfo: request.value(forHTTPHeaderField: "X-MMe-Client-Info"),
                                     status: statusCode,
                                     serial: request.value(forHTTPHeaderField: "X-Apple-I-SRL-NO"),
                                     userAgent: request.value(forHTTPHeaderField: "User-Agent"))""", count=2)

# Do not rotate, change preferences or override an explicit choice during a login.
edit(provider, "servers: UserDefaults.standard.disableAnisetteRotation ?",
     "servers: (BBLoginAttempt.current != nil || UserDefaults.standard.disableAnisetteRotation) ?")
edit(provider, "let provider = SideSign.AnisetteDataManager.shared", """if let attempt = BBLoginAttempt.current, !attempt.selected.isEmpty,
           servers[startIndex].absoluteString != attempt.selected {
            throw AnisetteError.noServersConfigured
        }
        let provider = SideSign.AnisetteDataManager.shared""")
# A confirmed first-login mismatch may use a single isolated enrollment.
# The original identity/blob are untouched until Apple authenticates.
edit(provider, "let existingBlob = AnisetteConfigManager.shared.anisetteAdiBlob.flatMap { Data(base64Encoded: $0) }",
     """let recovery = BBLoginAttempt.current
        let previousIdentifier = AnisetteConfigManager.shared.anisetteIdentifier
        let previousBlob = AnisetteConfigManager.shared.anisetteAdiBlob
        var recoveryConfigSnapshot: Data?
        if let recovery, recovery.recoveryIdentifier != nil {
            guard BBLoginSync.enabled(recovery.selected), BBLoginSync.unlinkedAccount else {
                throw BBLoginNotice(.sync, action: .changed)
            }
            recoveryConfigSnapshot = try await AnisetteConfigManager.shared.bbRecoveryConfigSnapshot()
        }
        let existingBlob = recovery?.recoveryIdentifier == nil ?
            previousBlob.flatMap { Data(base64Encoded: $0) } : nil""")
edit(provider, "let identifier = await AnisetteConfigManager.shared.resolveDeviceIdentifier()", """recovery?.noteSavedIdentity(existingBlob != nil)
        let identifier: UUID
        if let fresh = recovery?.recoveryIdentifier { identifier = fresh }
        else { identifier = await AnisetteConfigManager.shared.resolveDeviceIdentifier() }""")
edit(provider, "let headers = await AnisetteConfigManager.shared.makeRequestHeaders()", """var headers = await AnisetteConfigManager.shared.makeRequestHeaders()
        let usedSetUpSerial = existingBlob == nil && headers.serialNumber == nil
        if usedSetUpSerial {
            headers.serialNumber = BBLoginSerial.setUpSerial
        }""")
edit(provider, "let (anisetteData, newAdiBlob) = try await provider.fetchAnisetteDataWithFailover(",
     "let (fetchedAnisetteData, newAdiBlob) = try await provider.fetchAnisetteDataWithFailover(")
edit(provider, "if let freshBlob = newAdiBlob {", """var anisetteData = fetchedAnisetteData
        // LiveContainer#1857: Apple answers GrandSlam init with -20970 when the
        // cpd serial is "0" for an identity provisioned with C02000010000.
        // Sign in with the serial the identity was made with. SideStore@41ced8cb
        // restored signInSerial ("0") here.
        let reusedMarkedIdentity = existingBlob != nil && BBLoginSerial.wasProvisionedWithSetUpSerial(identifier)
        if usedSetUpSerial { BBLoginSerial.rememberProvisioned(identifier) }
        BBLoginIdentity.rememberServer(UserDefaults.standard.menuAnisetteURL)
        anisetteData.serialNumber = BBLoginSerial.appleSerial(
            current: anisetteData.serialNumber, provisionedNow: usedSetUpSerial,
            reusedMarkedIdentity: reusedMarkedIdentity, customSerial: headers.serialNumber)
        if let recovery, recovery.recoveryIdentifier != nil {
            guard let recoveryConfigSnapshot else { throw BBLoginNotice(.sync, action: .changed) }
            try recovery.stageRecovery(blob: newAdiBlob, previousIdentifier: previousIdentifier,
                                       previousBlob: previousBlob, configSnapshot: recoveryConfigSnapshot)
        } else if let freshBlob = newAdiBlob {""")
edit(provider, "UserDefaults.standard.menuAnisetteURL = successfulServer.absoluteString", """if BBLoginAttempt.current == nil || UserDefaults.standard.menuAnisetteURL.isEmpty {
                    UserDefaults.standard.menuAnisetteURL = successfulServer.absoluteString
                }""")

# The original viewDidLoad forced a catalog sync even in offline mode. Its
# saveLocalServers could silently replace the selection before the first tap.
start = screen.read_text().index("        // fetch anisette servers asap")
stop = screen.read_text().index("        self.signInButton.activityIndicatorView.style", start)
edit(screen, screen.read_text()[start:stop], "")
edit(screen, "    private weak var toastView: ToastView?", """    var bbLoginPermit: BBLoginPermit?
    private var bbChecking: Task<Void, Never>?
    private var bbChoice: CheckedContinuation<Int, Error>?
    private weak var toastView: ToastView?""")
edit(screen, "    @IBAction func authenticate()", "    func bbSubmit()")
edit(screen, "    @IBAction func cancel(_ sender: UIBarButtonItem)\n    {",
     "    @IBAction func cancel(_ sender: UIBarButtonItem)\n    {\n        bbStopCheck()")
edit(screen, "        super.viewDidDisappear(animated)", """        super.viewDidDisappear(animated)
        if isBeingDismissed || navigationController?.isBeingDismissed == true { bbStopCheck() }""")
append(screen, "Screen.swift")
edit(flow, "    private var isPresenterAvailable: Bool {", """    @MainActor var bbLoginPermit: BBLoginPermit? { presentedAuthVC?.bbLoginPermit }

    @MainActor var bbLoginVisible: Bool {
        guard let screen = presentedAuthVC else { return false }
        return screen.viewIfLoaded?.window != nil && !screen.isBeingDismissed && !navigationController.isBeingDismissed
    }

    private var isPresenterAvailable: Bool {""")

# Catch only the existing credential submission. Native credentials() awaits
# a fresh tap. The XPC adapter requires an explicit decision before another prompt.
edit(operation, "try await self.signIn(appleID: appleID, password: password)",
     "try await self.bbAuthenticate(appleID: appleID, password: password)")
edit(operation, r'''                self.debugLog("[SignInOperation] authenticationLoop: Attempt failed with error: \(error)")
                await handler.handleSignInResult(.failure(error))''', '''                try await self.bbCheckLogin()
                let safe = Self.bbClassify(error, stage: .apple)
                if safe is CancellationError { throw CancellationError() }
                await handler.handleSignInResult(.failure(safe))
                if let bridge = handler as? BloomSignAuthHandler, !(await bridge.bbMayPromptAgain) {
                    throw CancellationError()
                }''')
edit(operation, r'''            self.debugLog("[SignInOperation] execute caught error during authentication: \(error). Cleaning up...")
            if !AuthManager.shared.hasStoredPassword &&
               !AuthManager.shared.hasStoredXcodeToken
            {
                await AuthManager.shared.signOut()
            }''', '''            // A failed interactive login must not deactivate an existing account.
            self.debugLog("[SignInOperation] Interactive sign-in did not finish.")''')
edit(operation, r'''self.debugLog("[SignInOperation] finalizeAuthentication: Failure result - \(error.localizedDescription)")''',
     '''self.debugLog("[SignInOperation] Closing failed sign-in.")''')
edit(operation, "let anisetteData = try await self.getAnisetteData()", """let anisetteData = try await self.getAnisetteData()
        try await self.bbCheckLogin()
        guard let permit = await self.bbPermit else { throw CancellationError() }
        try permit.validate()
        if let recovery = BBLoginAttempt.current, recovery.recoveryIdentifier != nil {
            guard let enrollment = recovery.recoveryEnrollment(),
                  await AnisetteConfigManager.shared.bbEnrollmentStillValid(enrollment, selected: recovery.selected)
            else { throw BBLoginNotice(.sync, action: .changed) }
        }
        BBLoginAttempt.current?.enter(.apple)""")
edit(operation, "AuthManager.shared.adsid = session.dsid",
     """try await self.bbCheckLogin()
        if let recovery = BBLoginAttempt.current, recovery.recoveryIdentifier != nil {
            guard let enrollment = recovery.recoveryEnrollment(),
                  await BBLoginSync.active(recovery.selected) else { throw BBLoginNotice(.sync, action: .changed) }
            try permit.validate()
            guard await AnisetteConfigManager.shared.bbCommitEnrollment(enrollment, selected: recovery.selected)
            else { throw BBLoginNotice(.sync, action: .changed) }
        }
        AuthManager.shared.adsid = session.dsid""")
edit(operation, "await handler.accountRepair(url: url, message: message)", """BBLoginAttempt.current?.enter(.account)
                return await handler.accountRepair(url: url, message: message)""")
edit(operation, "try await handler.verificationCode(for: request)", """BBLoginAttempt.current?.enter(.verification)
                try await self.bbCheckLogin()
                return try await handler.verificationCode(for: request)""")
edit(operation, "let team = try await self.fetchTeam(for: account, session: session)", """let team: ALTTeam
        do {
            team = try await Self.bbPortal { try await self.fetchTeam(for: account, session: session) }
        } catch let notice as BBLoginNotice {
            if let bridge = self.signInHandler as? BloomSignAuthHandler {
                await bridge.handleSignInResult(.failure(notice))
            }
            throw notice
        }""")
append(operation, "Policy.swift")
append(operation, "Interactive.swift")
append(core / "Anisette/AnisetteConfigManager.swift", "Preflight.swift")
append(core / "Anisette/AnisetteConfigManager.swift", "Sync.swift")
append(core / "Anisette/AnisetteConfigManager.swift", "Select.swift")

# Validate every anchor before changing any file. Fail closed on source drift.
for path, source in changes.items():
    path.write_text(source)

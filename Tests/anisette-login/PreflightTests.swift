// All transport and persistence are local fixtures. No credential service is called.
extension LoginChecks {
    @MainActor static func verifyPreflight() async throws {
        typealias Issue = BBLoginNotice
        let ud = UserDefaults.standard
        let selected = ud.menuAnisetteURL
        let alternate = "https://ani.sidestore.io"
        let catalog = AnisetteServersManager.defaultSource
        let path = "/v3/client_info"
        let servers = AnisetteServersManager.shared
        let config = AnisetteConfigManager.shared
        let metadata = Data(#"{"client_info":"fixture","user_agent":"agent","token":"PRIVATE","deviceUniqueIdentifier":"PRIVATE"}"#.utf8)
        let list = Data("""
            {"servers":[{"address":"\(alternate)"},{"address":"https://untrusted.test"},
                {"address":"https://mac-ani.jkcoxson.com","isHidden":true},{"address":"\(selected)"}]}
            """.utf8)
        let refuse: BBLoginPreflight.Choice = { _, _ in preconditionFailure("unexpected interaction") }
        func http(_ url: URL, _ status: Int, _ fields: [String: String] = [:]) -> HTTPURLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: fields)!
        }
        @MainActor func expect(_ action: Issue.Action, _ work: () async throws -> Void) async throws {
            do { try await work(); preconditionFailure("flow continued") }
            catch let issue as Issue {
                precondition(issue.action == action && issue.stage == .sync)
                for language in ["es", "en", "pt-BR"] {
                    precondition(!issue.message(language).contains("PRIVATE"))
                }
            }
        }
        await servers.saveLocalServers([])
        await config.saveConfig(AnisetteConfig())
        await config.deleteConfigFile()
        var urls = [String]()
        let first = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            let req = try BBLoginSync.request(url)
            precondition(req.httpMethod == "GET" && req.httpBody == nil && (req.allHTTPHeaderFields ?? [:]).isEmpty)
            precondition(req.timeoutInterval == 4 && req.url == url && !req.httpShouldHandleCookies)
            urls.append(url.absoluteString)
            return url.absoluteString == catalog ? list : metadata
        })
        let saved = await config.loadConfig()
        let visible = await servers.getActiveServerURLs()
        let file = try Data(contentsOf: config.configFileURL)
        precondition(urls == [catalog, selected + path] && visible == [alternate, selected])
        precondition(first.status == .updated && first.selected == selected && config.anisetteIdentifier == nil)
        precondition(saved.clientInfo == "fixture" && saved.customDeviceID == "unchanged")
        precondition(!String(decoding: file, as: UTF8.self).contains("PRIVATE"))
        let count = await SideSign.AnisetteDataManager.shared.cleared
        let again = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in metadata })
        let after = await SideSign.AnisetteDataManager.shared.cleared
        precondition(again.status == .unchanged && count == after)
        let custom = Data(#"{"client_info":"approved","user_agent":"agent"}"#.utf8)
        for choice in [1, 0] {
            let result = try await BBLoginPreflight.prepare(check: {}, choose: { _, labels in
                precondition(labels.count == 2)
                return choice
            }, download: { _ in custom })
            let updated = await config.loadConfig()
            precondition(result.status == (choice == 1 ? .kept : .updated) && !result.allowRepair)
            precondition(updated.clientInfo == (choice == 1 ? "fixture" : "approved"))
        }
        print("PASS: first login, trusted bootstrap, GET privacy, disk readback, unchanged and consent")

        for invalid in ["https://untrusted.test", "http://ani.sidestore.io", selected + ":8443",
                        "https://private@ani.sidestore.io", selected + "/extra"] {
            try await expect(.configuration) { _ = try BBLoginSync.request(URL(string: invalid + path)!) }
        }
        let endpoint = URL(string: selected + path)!
        try await expect(.response) { try BBLoginSync.validate(http(URL(string: alternate + path)!, 200), endpoint: endpoint) }
        try await expect(.response) { try BBLoginSync.validate(http(endpoint, 200, ["Content-Length":"32769"]), endpoint: endpoint) }
        let source = URL(string: catalog)!
        try await expect(.wait) { try BBLoginSync.validate(http(source, 503), endpoint: source) }
        for (status, headers, expected) in [(429, [:], Issue.Action.wait), (503, ["Retry-After":"3"], .wait),
                (502, ["Retry-After":"bad"], .wait), (200, ["Retry-After":"Wed, 21 Oct 2037 07:28:00 GMT"], .wait),
                (401, [:], .denied), (403, [:], .denied), (404, [:], .configuration)] {
            try await expect(expected) {
                _ = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
                    try BBLoginSync.validate(http(url, status, headers), endpoint: url)
                    return custom
                })
            }
        }
        for (code, action) in [(URLError.Code.notConnectedToInternet, Issue.Action.offline),
                               (.timedOut, .timeout), (.secureConnectionFailed, .network)] {
            try await expect(action) {
                _ = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in throw URLError(code) })
            }
        }
        try await expect(.response) {
            _ = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in Data("<html>PRIVATE".utf8) })
        }
        var offers = 0
        for cancel in [true, false] {
            urls.removeAll()
            do {
                let accepted = try await BBLoginPreflight.prepare(check: {}, choose: { _, options in
                    precondition(ud.menuAnisetteURL == selected && options.count == 1 && options[0].hasSuffix(alternate))
                    offers += 1
                    if cancel { throw CancellationError() }
                    return 0
                }, download: { url in
                    urls.append(url.absoluteString)
                    if url.absoluteString == selected + path {
                        try BBLoginSync.validate(http(url, 503), endpoint: url)
                    }
                    return custom
                })
                precondition(!cancel && !accepted.allowRepair && accepted.selected == alternate)
                precondition(urls == [selected + path, alternate + path] && ud.menuAnisetteURL == alternate)
            } catch is CancellationError {
                precondition(cancel && urls == [selected + path] && ud.menuAnisetteURL == selected)
            }
        }
        precondition(offers == 2)
        try await expect(.changed) { try first.validate() }
        offers = 0
        try await expect(.provider) {
            _ = try await BBLoginPreflight.prepare(check: {}, choose: { _, _ in offers += 1; return 0 },
                download: { url in try BBLoginSync.validate(http(url, 502), endpoint: url); return custom })
        }
        precondition(offers == 1 && ud.menuAnisetteURL == selected)
        print("PASS: no redirects, size, TLS, offline, timeout, 401/403, Retry-After/429, explicit provider change once")

        for mode in 0..<3 {
            AuthManager.shared.isAuthenticated = mode == 0
            ud.useOnDeviceAnisette = mode == 1
            ud.isAnisetteOfflineMode = mode == 2
            let skip = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in fatalError("unexpected GET") })
            precondition(skip.status == .skipped && !skip.allowRepair)
        }
        ud.isAnisetteOfflineMode = false
        try await expect(.changed) {
            _ = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in
                ud.menuAnisetteURL = alternate
                return metadata
            })
        }
        ud.menuAnisetteURL = selected
        _ = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in
            try await expect(.busy) {
                _ = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in fatalError("concurrent GET") })
            }
            return custom
        })
        let cancelled = Task { @MainActor in
            try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return metadata
            })
        }
        do { _ = try await cancelled.value; preconditionFailure("cancel ignored") }
        catch is CancellationError {}
        let stable = await config.loadConfig()
        precondition(!BBLoginPreflight.running && stable.clientInfo == "approved")
        for stage in [BBLoginAttempt.Stage.apple, .verification, .portal] {
            for status in [503, 200] {
                var attempts = 0
                do {
                    try await BBLoginBudget.run(selected: selected, check: {}, attempt: { trace in
                        attempts += 1
                        trace.enter(stage)
                        do { try trace.check(http(endpoint, status), data: Data("<html>PRIVATE</html>".utf8)) }
                        catch let failure as BBLoginAttempt.Failure { throw failure }
                        catch { throw SignInOperation.bbClassify(error, stage: trace.stage) }
                    }, repair: { fatalError("ambiguous replay") })
                    preconditionFailure("invalid response accepted")
                } catch let issue as Issue {
                    precondition(issue.stage == stage && issue.action == .response && issue.code == status && attempts == 1)
                    precondition(!issue.diagnostic.contains("PRIVATE") && !issue.message("es").contains("PRIVATE"))
                }
            }
        }
        for code in [502, 503] {
            do {
                try await BBLoginBudget.run(selected: selected, check: {}, attempt: { trace in
                    trace.enter(.apple)
                    try trace.rejection(code, operation: "init", status: [:], body: [:], http: 200)
                }, repair: { fatalError("ambiguous Apple status") })
                preconditionFailure("Apple error accepted")
            } catch let issue as Issue { precondition(issue.code == code && issue.action == .response) }
        }
        let invalid = SideSign.ServerError.invalidResponseFormat(rawPayload: "PRIVATE")
        let safe = SignInOperation.bbClassify(invalid, stage: .apple) as! Issue
        precondition(safe.action == .response && !safe.localizedDescription.contains("PRIVATE"))
        print("PASS: active session, on-device/offline, selection race, concurrency, cancellation, HTML/503 before and after 2FA, redaction")

        // Actual XPC prompt serialization. Invalid configuration must never ask
        // for credentials. Even a forged "confirm" cannot resume a stopped flow.
        let bridge = BloomSignAuthHandler { json, reply in
            let prompt = try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
            let kind = prompt["kind"] as! String
            precondition(["login-notice", "login-reauth"].contains(kind))
            precondition(!json.contains("PRIVATE") && !json.contains("https://"))
            reply(#"["confirm"]"#)
        }
        ud.menuAnisetteURL = "https://untrusted.test"
        do { _ = try await bridge.credentials(); preconditionFailure("untrusted provider") }
        catch is CancellationError {}
        ud.menuAnisetteURL = selected
        for stage in [BBLoginAttempt.Stage.apple, .verification, .portal] {
            await bridge.handleSignInResult(.failure(Issue(stage, 1100)))
            precondition(bridge.bbMayPromptAgain == (stage == .apple))
            await bridge.handleSignInResult(.failure(Issue(stage, 503)))
            precondition(!bridge.bbMayPromptAgain)
        }
        let dismiss = BloomSignAuthHandler { _, reply in reply(nil) }
        await dismiss.handleSignInResult(.failure(Issue(.apple, 1100)))
        precondition(!dismiss.bbMayPromptAgain)
        AuthManager.shared.isAuthenticated = true
        do { _ = try await bridge.credentials(); preconditionFailure("active session") }
        catch is CancellationError {}
        AuthManager.shared.isAuthenticated = false
        ud.useOnDeviceAnisette = true
        do { _ = try await dismiss.credentials(); preconditionFailure("dismissal ignored") }
        catch is CancellationError {}
        ud.useOnDeviceAnisette = false
        print("PASS: XPC notices, 1100 consent, no reauthentication loop, original credential prompt cancellation")
    }
}

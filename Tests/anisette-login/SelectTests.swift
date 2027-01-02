// Local fixtures only. No Apple login, credentials, or live Anisette servers.
extension LoginChecks {
    @MainActor static func verifySelect() async throws {
        let ud = UserDefaults.standard
        let selected = "https://new.ani.sidestore.io"
        let mac = "https://mac-ani.jkcoxson.com"
        let other = "https://ani.sidestore.io"
        let path = "/v3/client_info"
        let servers = AnisetteServersManager.shared
        let config = AnisetteConfigManager.shared
        let metadata = Data(#"{"client_info":"fixture","user_agent":"agent"}"#.utf8)
        let html = Data("<html>busy</html>".utf8)
        let refuse: BBLoginPreflight.Choice = { _, _ in preconditionFailure("unexpected interaction") }
        let openSession: (String) async throws -> Bool = { _ in true }
        func http(_ url: URL, _ status: Int) -> HTTPURLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        }

        precondition(BBLoginSelect.candidates(current: selected) == [selected, mac, other])
        precondition(BBLoginSelect.candidates(current: mac).first == mac)
        precondition(BBLoginSelect.valid(metadata) != nil)
        precondition(BBLoginSelect.valid(html) == nil)
        precondition(BBLoginSelect.valid(Data(#"{"client_info":"fixture"}"#.utf8)) == nil)

        let identifier = UUID()
        let blob = Data([1, 2, 3, 4]).base64EncodedString()
        BBLoginSerial.rememberProvisioned(identifier)
        precondition(!BBLoginSelect.shouldReset(identifier: identifier.uuidString, blob: blob, selected: selected,
                                                previousSelected: selected, recordedServer: selected, provision: .ready))
        precondition(!BBLoginSelect.shouldReset(identifier: identifier.uuidString, blob: blob, selected: selected,
                                                previousSelected: selected, recordedServer: selected, provision: .unknown))
        precondition(!BBLoginSelect.shouldReset(identifier: nil, blob: nil, selected: selected,
                                                previousSelected: selected, recordedServer: nil, provision: .unknown))
        precondition(BBLoginSelect.shouldReset(identifier: identifier.uuidString, blob: blob, selected: selected,
                                               previousSelected: selected, recordedServer: selected, provision: .missing))
        precondition(BBLoginSelect.shouldReset(identifier: identifier.uuidString, blob: blob, selected: mac,
                                               previousSelected: selected, recordedServer: selected, provision: .ready))
        precondition(BBLoginSelect.shouldReset(identifier: identifier.uuidString, blob: blob, selected: mac,
                                               previousSelected: selected, recordedServer: nil, provision: .unknown))
        let legacy = UUID()
        precondition(BBLoginSelect.shouldReset(identifier: legacy.uuidString, blob: blob, selected: selected,
                                               previousSelected: selected, recordedServer: selected, provision: .ready))

        let endpoint = URL(string: selected + "/v3/get_headers")!
        let request = try BBLoginSelect.headersRequest(endpoint, identifier: identifier.uuidString, blob: blob)
        precondition(request.httpMethod == "POST" && request.timeoutInterval == 4 && !request.httpShouldHandleCookies)
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        precondition(body.contains("identifier") && body.contains("adi_pb"))
        precondition(!body.contains("password") && !body.contains("token") && !body.contains("appleid"))
        do {
            _ = try BBLoginSelect.headersRequest(URL(string: "https://evil.test/v3/get_headers")!,
                                                 identifier: identifier.uuidString, blob: blob)
            preconditionFailure("untrusted headers probe")
        } catch is BBLoginNotice {}
        let ready = Data(#"{"X-Apple-I-MD":"otp","X-Apple-I-MD-M":"machine"}"#.utf8)
        precondition(BBLoginSelect.provisionStatus(ready, response: http(endpoint, 200), endpoint: endpoint) == .ready)
        precondition(BBLoginSelect.provisionStatus(Data(#"{"result":"GetHeadersError"}"#.utf8),
                                                   response: http(endpoint, 200), endpoint: endpoint) == .missing)
        precondition(BBLoginSelect.provisionStatus(html, response: http(endpoint, 503), endpoint: endpoint) == .unknown)
        precondition(BBLoginSelect.provisionStatus(html, response: http(endpoint, 200), endpoint: endpoint) == .unknown)
        precondition(BBLoginSelect.held(http(endpoint, 429)))
        precondition(BBLoginSelect.held(HTTPURLResponse(url: endpoint, statusCode: 503, httpVersion: nil,
                                                        headerFields: ["Retry-After": "3"])!))
        do {
            _ = try BBLoginSelect.provisioningRequest("https://evil.test")
            preconditionFailure("untrusted provisioning probe")
        } catch is BBLoginNotice {}
        let start = try BBLoginSelect.provisioningRequest(selected)
        precondition(start.url?.absoluteString == selected + "/v3/provisioning_session" && start.httpBody == nil)
        print("PASS: server order, valid Anisette decode, reset predicates, private headers probe")

        await servers.saveLocalServers([
            AnisetteServerItem(name: selected, address: selected),
            AnisetteServerItem(name: mac, address: mac),
            AnisetteServerItem(name: other, address: other)
        ])
        await config.saveConfig(AnisetteConfig(clientInfo: "kept-client", userAgent: "kept-agent", customXcodeVersion: "original"))
        ud.menuAnisetteURL = selected
        ud.set("kept-client", forKey: "customAnisetteClientInfo")
        ud.set("kept-agent", forKey: "customAnisetteUserAgent")
        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        BBLoginIdentity.rememberServer(selected)
        var probed = [String]()
        let kept = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            probed.append(url.absoluteString)
            precondition(url.absoluteString.hasSuffix(path))
            if url.host == "new.ani.sidestore.io" {
                try BBLoginSync.validate(http(url, 503), endpoint: url)
            }
            if url.host == "mac-ani.jkcoxson.com" { return html }
            return metadata
        }, provision: { _, _, _ in .ready }, session: openSession)
        precondition(kept.selected == other && ud.menuAnisetteURL == other && kept.status == .kept)
        precondition(probed == [selected + path, mac + path, other + path])
        precondition(config.anisetteIdentifier == nil && config.anisetteAdiBlob == nil)
        let headers = await config.loadConfig()
        precondition(headers.clientInfo == "kept-client" && headers.userAgent == "kept-agent")

        ud.menuAnisetteURL = selected
        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        BBLoginSerial.rememberProvisioned(identifier)
        BBLoginIdentity.rememberServer(selected)
        var provisionCalls = 0
        let preserved = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            precondition(url.absoluteString == selected + path)
            return Data(#"{"client_info":"kept-client","user_agent":"kept-agent"}"#.utf8)
        }, provision: { address, _, _ in
            provisionCalls += 1
            precondition(address == selected)
            return .ready
        }, session: { _ in preconditionFailure("working identity must not start provisioning") })
        precondition(preserved.selected == selected && provisionCalls == 1)
        precondition(config.anisetteIdentifier == identifier.uuidString && config.anisetteAdiBlob == blob)

        let matching = Data(#"{"client_info":"kept-client","user_agent":"kept-agent"}"#.utf8)
        let missing = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in matching },
                                                         provision: { _, _, _ in .missing }, session: openSession)
        precondition(missing.selected == selected)
        precondition(config.anisetteIdentifier == nil && config.anisetteAdiBlob == nil)

        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        BBLoginSerial.rememberProvisioned(identifier)
        BBLoginIdentity.rememberServer(selected)
        var unknownSessions = [String]()
        let recovered = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in matching },
                                                           provision: { _, _, _ in .unknown },
                                                           session: { address in
            unknownSessions.append(address)
            return true
        })
        precondition(recovered.selected == mac && ud.menuAnisetteURL == mac)
        precondition(unknownSessions == [mac])
        precondition(config.anisetteIdentifier == nil && config.anisetteAdiBlob == nil)

        await config.deleteConfigFile()
        ud.set(nil, forKey: "customAnisetteClientInfo")
        ud.set(nil, forKey: "customAnisetteUserAgent")
        ud.set(nil, forKey: "customAnisetteXcodeVersion")
        await config.saveConfig(AnisetteConfig(clientInfo: "old", userAgent: "old", customXcodeVersion: "original"))
        await config.deleteConfigFile()
        config.anisetteIdentifier = nil
        config.anisetteAdiBlob = nil
        let fresh = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in metadata },
                                                       session: openSession)
        let freshConfig = await config.loadConfig()
        precondition(fresh.status == .updated && fresh.allowRepair && freshConfig.clientInfo == "fixture")
        print("PASS: skip invalid servers, reset only when needed, preserve a working identity, update fresh metadata")

        // Previously used installation: saved server answers client_info, but
        // get_headers cannot return Anisette data. Wizard must overwrite it.
        ud.menuAnisetteURL = selected
        await config.saveConfig(AnisetteConfig(clientInfo: "kept-client", userAgent: "kept-agent", customXcodeVersion: "original"))
        ud.set("kept-client", forKey: "customAnisetteClientInfo")
        ud.set("kept-agent", forKey: "customAnisetteUserAgent")
        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        BBLoginSerial.rememberProvisioned(identifier)
        BBLoginIdentity.rememberServer(selected)
        var staleTried = [String]()
        var staleSessions = [String]()
        let replaced = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            staleTried.append(url.absoluteString)
            precondition(url.absoluteString.hasSuffix(path))
            return matching
        }, provision: { address, _, _ in
            precondition(address == selected)
            return .missing
        }, session: { address in
            staleSessions.append(address)
            precondition(!staleSessions.dropLast().contains(address))
            return address == other
        })
        precondition(replaced.selected == other && ud.menuAnisetteURL == other)
        precondition(staleTried == [selected + path, mac + path, other + path])
        precondition(staleSessions == [selected, mac, other])
        precondition(config.anisetteIdentifier == nil && config.anisetteAdiBlob == nil)
        let replacedHeaders = await config.loadConfig()
        precondition(replacedHeaders.clientInfo == "kept-client" && replaced.status == .unchanged)

        // Working existing installation keeps its server, identity and headers.
        ud.menuAnisetteURL = selected
        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        BBLoginSerial.rememberProvisioned(identifier)
        BBLoginIdentity.rememberServer(selected)
        var workingTried = [String]()
        var workingHeaders = 0
        let working = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            workingTried.append(url.absoluteString)
            precondition(url.absoluteString == selected + path)
            return matching
        }, provision: { address, gotIdentifier, gotBlob in
            workingHeaders += 1
            precondition(address == selected && gotIdentifier == identifier.uuidString && gotBlob == blob)
            return .ready
        }, session: { _ in preconditionFailure("working installation must keep its identity") })
        precondition(working.selected == selected && ud.menuAnisetteURL == selected && working.status == .unchanged)
        precondition(workingTried == [selected + path] && workingHeaders == 1)
        precondition(config.anisetteIdentifier == identifier.uuidString && config.anisetteAdiBlob == blob)

        // Previously used, signed-out installation: leftover Apple ID, DSID and
        // stored credentials remain, but wizard sign-in may still replace a
        // saved server that cannot return headers and reset only adi.pb.
        AuthManager.shared.isAuthenticated = false
        AuthManager.shared.hasStoredPassword = true
        AuthManager.shared.hasStoredXcodeToken = true
        AuthManager.shared.currentAppleID = "previous@example.test"
        AuthManager.shared.adsid = "leftover-dsid"
        ud.menuAnisetteURL = selected
        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        BBLoginSerial.rememberProvisioned(identifier)
        BBLoginIdentity.rememberServer(selected)
        var leftoverTried = [String]()
        let leftover = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            leftoverTried.append(url.absoluteString)
            return matching
        }, provision: { address, _, _ in
            precondition(address == selected)
            return .missing
        }, session: { address in
            address == other
        })
        precondition(!BBLoginSync.unlinkedAccount)
        precondition(leftover.selected == other && ud.menuAnisetteURL == other)
        precondition(leftoverTried == [selected + path, mac + path, other + path])
        precondition(config.anisetteIdentifier == nil && config.anisetteAdiBlob == nil)
        precondition(AuthManager.shared.hasStoredPassword && AuthManager.shared.hasStoredXcodeToken)
        precondition(AuthManager.shared.currentAppleID == "previous@example.test")
        precondition(AuthManager.shared.adsid == "leftover-dsid")
        let leftoverHeaders = await config.loadConfig()
        precondition(leftoverHeaders.clientInfo == "kept-client" && leftoverHeaders.userAgent == "kept-agent")

        // The same leftover account keeps a still-working identity and server.
        ud.menuAnisetteURL = selected
        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        BBLoginSerial.rememberProvisioned(identifier)
        BBLoginIdentity.rememberServer(selected)
        let leftoverWorking = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            precondition(url.absoluteString == selected + path)
            return matching
        }, provision: { _, _, _ in .ready },
           session: { _ in preconditionFailure("working leftover installation must keep its identity") })
        precondition(leftoverWorking.selected == selected && ud.menuAnisetteURL == selected)
        precondition(config.anisetteIdentifier == identifier.uuidString && config.anisetteAdiBlob == blob)
        precondition(AuthManager.shared.currentAppleID == "previous@example.test" && AuthManager.shared.adsid == "leftover-dsid")

        // Background metadata repair must not reset adi.pb or leftover account data.
        let repaired = try await BBLoginSync.repair(selected, before: leftoverHeaders, check: {}, download: { _ in
            BBPublicClient(client: "kept-client", agent: "kept-agent", xcode: nil)
        })
        precondition(!repaired)
        precondition(ud.menuAnisetteURL == selected)
        precondition(config.anisetteIdentifier == identifier.uuidString && config.anisetteAdiBlob == blob)
        precondition(AuthManager.shared.hasStoredPassword && AuthManager.shared.adsid == "leftover-dsid")

        AuthManager.shared.hasStoredPassword = false
        AuthManager.shared.hasStoredXcodeToken = false
        AuthManager.shared.currentAppleID = nil
        AuthManager.shared.adsid = nil

        AuthManager.shared.isAuthenticated = true
        ud.menuAnisetteURL = selected
        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        let authenticated = try await BBLoginPreflight.prepare(check: {}, choose: refuse,
                                                              download: { _ in fatalError("authenticated GET") })
        precondition(authenticated.status == .skipped)
        precondition(ud.menuAnisetteURL == selected)
        precondition(config.anisetteIdentifier == identifier.uuidString && config.anisetteAdiBlob == blob)
        AuthManager.shared.isAuthenticated = false
        print("PASS: overwrite a saved server that cannot return Anisette data; keep a working installation")

        // Existing installs never wrote the wizard menu key, so login stays automatic.
        ud.set(nil, forKey: BBWizardAnisetteChoice.key)
        precondition(BBWizardAnisetteChoice.resolved() == BBWizardAnisetteChoice.automatic)
        precondition(BBWizardAnisetteChoice.isAutomatic)
        ud.menuAnisetteURL = selected
        var automaticTried = [String]()
        let automatic = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            automaticTried.append(url.absoluteString)
            if url.host == "new.ani.sidestore.io" {
                try BBLoginSync.validate(http(url, 503), endpoint: url)
            }
            return matching
        }, session: openSession)
        precondition(automatic.selected == mac && ud.menuAnisetteURL == mac)
        precondition(automaticTried == [selected + path, mac + path])
        precondition(BBWizardAnisetteChoice.isAutomatic)

        // Manual choice uses only that server and does not fail over.
        precondition(BBWizardAnisetteChoice.save(other))
        precondition(!BBWizardAnisetteChoice.isAutomatic && ud.menuAnisetteURL == other)
        ud.menuAnisetteURL = selected
        var manualTried = [String]()
        let manual = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            manualTried.append(url.absoluteString)
            precondition(url.absoluteString == other + path)
            return matching
        }, session: { address in
            precondition(address == other)
            return true
        })
        precondition(manual.selected == other && ud.menuAnisetteURL == other)
        precondition(manualTried == [other + path])

        do {
            _ = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
                precondition(url.host == "ani.sidestore.io")
                try BBLoginSync.validate(http(url, 503), endpoint: url)
                return matching
            }, session: openSession)
            preconditionFailure("manual server failure switched away")
        } catch let issue as BBLoginNotice {
            precondition(issue.action == .manualServer && issue.stage == .sync)
            precondition(issue.message("es").contains("Automático"))
            precondition(Set(["es", "en", "pt-BR"].map { issue.message($0) }).count == 3)
        }
        precondition(ud.menuAnisetteURL == other)

        // Switching back to Automático restores the trusted-server scan.
        precondition(BBWizardAnisetteChoice.save(BBWizardAnisetteChoice.automatic))
        precondition(BBWizardAnisetteChoice.isAutomatic && ud.menuAnisetteURL == other)
        ud.menuAnisetteURL = selected
        var restoredTried = [String]()
        let restored = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { url in
            restoredTried.append(url.absoluteString)
            if url.host == "new.ani.sidestore.io" { return html }
            return matching
        }, session: openSession)
        precondition(restored.selected == mac && ud.menuAnisetteURL == mac)
        precondition(restoredTried == [selected + path, mac + path])

        // Reset clears only the Anisette identity. Headers and leftover credentials stay.
        await config.saveConfig(AnisetteConfig(clientInfo: "kept-client", userAgent: "kept-agent", customXcodeVersion: "original"))
        ud.set("kept-client", forKey: "customAnisetteClientInfo")
        ud.set("kept-agent", forKey: "customAnisetteUserAgent")
        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        BBLoginSerial.rememberProvisioned(identifier)
        BBLoginIdentity.rememberServer(selected)
        AuthManager.shared.hasStoredPassword = true
        AuthManager.shared.hasStoredXcodeToken = true
        AuthManager.shared.currentAppleID = "previous@example.test"
        AuthManager.shared.adsid = "leftover-dsid"
        await BBLoginSelect.resetKeepingHeaders()
        let resetHeaders = await config.loadConfig()
        precondition(config.anisetteIdentifier == nil && config.anisetteAdiBlob == nil)
        precondition(resetHeaders.clientInfo == "kept-client" && resetHeaders.userAgent == "kept-agent")
        precondition(AuthManager.shared.hasStoredPassword && AuthManager.shared.hasStoredXcodeToken)
        precondition(AuthManager.shared.currentAppleID == "previous@example.test")
        precondition(AuthManager.shared.adsid == "leftover-dsid")
        precondition(BBLoginIdentity.recordedServer() == nil)
        AuthManager.shared.hasStoredPassword = false
        AuthManager.shared.hasStoredXcodeToken = false
        AuthManager.shared.currentAppleID = nil
        AuthManager.shared.adsid = nil
        ud.set(nil, forKey: BBWizardAnisetteChoice.key)
        print("PASS: default automatic, manual pin without failover, switch back, and adi.pb reset")
    }
}

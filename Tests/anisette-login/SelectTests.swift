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
        }, provision: { _, _, _ in .ready })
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
        })
        precondition(preserved.selected == selected && provisionCalls == 1)
        precondition(config.anisetteIdentifier == identifier.uuidString && config.anisetteAdiBlob == blob)

        let matching = Data(#"{"client_info":"kept-client","user_agent":"kept-agent"}"#.utf8)
        let missing = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in matching },
                                                         provision: { _, _, _ in .missing })
        precondition(missing.selected == selected)
        precondition(config.anisetteIdentifier == nil && config.anisetteAdiBlob == nil)

        config.anisetteIdentifier = identifier.uuidString
        config.anisetteAdiBlob = blob
        BBLoginSerial.rememberProvisioned(identifier)
        BBLoginIdentity.rememberServer(selected)
        _ = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in matching },
                                               provision: { _, _, _ in .unknown })
        precondition(config.anisetteIdentifier == identifier.uuidString && config.anisetteAdiBlob == blob)

        await config.deleteConfigFile()
        ud.set(nil, forKey: "customAnisetteClientInfo")
        ud.set(nil, forKey: "customAnisetteUserAgent")
        ud.set(nil, forKey: "customAnisetteXcodeVersion")
        await config.saveConfig(AnisetteConfig(clientInfo: "old", userAgent: "old", customXcodeVersion: "original"))
        await config.deleteConfigFile()
        config.anisetteIdentifier = nil
        config.anisetteAdiBlob = nil
        let fresh = try await BBLoginPreflight.prepare(check: {}, choose: refuse, download: { _ in metadata })
        let freshConfig = await config.loadConfig()
        precondition(fresh.status == .updated && fresh.allowRepair && freshConfig.clientInfo == "fixture")
        print("PASS: skip invalid servers, reset only when needed, preserve a working identity, update fresh metadata")
    }
}

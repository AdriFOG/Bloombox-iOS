// A reachability check only: no account, pairing, or anisette request data.
private final class BloomBoxStopProbeRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let isTLS = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(isTLS ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let isTLS = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(isTLS ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}

enum BloomBoxServerAvailability {
    struct Candidate: Equatable {
        let name: String
        let url: URL
    }

    struct Outcome: Equatable {
        let candidate: Candidate?
        let attempted: Int
    }

    private static func endpoint(_ address: String) -> URL? {
        guard let input = URLComponents(string: address), input.scheme?.lowercased() == "https",
              let host = input.host?.lowercased(),
              host.range(of: #"^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*$"#,
                         options: .regularExpression) != nil,
              !host.hasSuffix(".local"), !host.hasSuffix(".localhost"),
              input.user == nil, input.password == nil, input.query == nil, input.fragment == nil,
              input.port == nil || input.port == 443 else { return nil }
        var origin = URLComponents()
        origin.scheme = "https"
        origin.host = host
        origin.path = "/"
        return origin.url
    }

    static func candidates(selected: String, entries: [(name: String, address: String)]) -> [Candidate] {
        let primary = endpoint(selected)
        let eligible = entries.compactMap { entry -> Candidate? in
            guard let url = endpoint(entry.address) else { return nil }
            return Candidate(name: entry.name, url: url)
        }
        let ordered = eligible.filter { $0.url == primary } + eligible.filter { $0.url != primary }
        var seen: Set<URL> = []
        var result: [Candidate] = []
        for candidate in ordered where seen.insert(candidate.url).inserted {
            result.append(candidate)
            if result.count == 4 { break }
        }
        return result
    }

    static func run(_ candidates: [Candidate], probe: (URL) async -> Bool) async -> Outcome {
        var attempted = 0
        for entry in candidates.prefix(4) {
            guard !Task.isCancelled else { break }
            attempted += 1
            let responded = await probe(entry.url)
            guard !Task.isCancelled else { break }
            if responded { return Outcome(candidate: entry, attempted: attempted) }
        }
        return Outcome(candidate: nil, attempted: attempted)
    }

    static func publicPageResponds(_ url: URL) async -> Bool {
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 2
        let session = URLSession(configuration: config, delegate: BloomBoxStopProbeRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
        request.httpMethod = "HEAD"
        do {
            let (_, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { return false }
            return (200..<300).contains(response.statusCode)
        } catch { return false }
    }
}

private struct BloomBoxServerAvailabilityPanel: View {
    let candidates: [BloomBoxServerAvailability.Candidate]
    @State private var runID: UUID?
    @State private var running = false
    @State private var summary: String?
    @State private var showGuide = false

    private func t(_ es: String, _ en: String) -> String {
        let language = Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"
        return language.lowercased().hasPrefix("es") ? es : en
    }

    var body: some View {
        Section {
            SwiftUI.Button(t("Comprobar hasta 4 servidores", "Check up to 4 servers")) {
                running = true
                summary = nil
                showGuide = false
                runID = UUID()
            }
            .disabled(running || candidates.isEmpty)
            if running { ProgressView(t("Comprobando conexión…", "Checking connection…")) }
            if let summary { Text(summary).font(.footnote) }
            if showGuide, let url = URL(string: "https://adrifog.github.io/Bloombox-iOS-Installer/nuevo.html?v=4#sidestore-login") {
                Link(t("Ver guía de conexión", "View connection guide"), destination: url)
            }
            if candidates.isEmpty {
                Text(t("No hay servidores HTTPS activos en el catálogo.", "No active HTTPS servers in the catalog."))
            }
        } footer: {
            Text(t("Solo comprueba la página pública. No envía datos de tu cuenta ni cambia el servidor.",
                   "Checks only the public page. No account data is sent and the server isn’t changed."))
        }
        .task(id: runID) {
            guard runID != nil, running else { return }
            let result = await BloomBoxServerAvailability.run(candidates, probe: BloomBoxServerAvailability.publicPageResponds)
            guard !Task.isCancelled else { return }
            running = false
            runID = nil
            if let candidate = result.candidate {
                summary = t("Respondió: \(candidate.name). Puedes elegirlo en la lista. Esto no confirma que el inicio de sesión funcione.",
                            "Responded: \(candidate.name). You can select it in the list. This doesn’t verify sign-in.")
            } else {
                showGuide = true
                summary = t("Ninguna de las \(result.attempted) páginas comprobadas respondió correctamente. Revisa la conexión o consulta la guía.",
                            "None of the \(result.attempted) checked pages responded successfully. Check your connection or see the guide.")
            }
        }
        .onDisappear { runID = nil; running = false }
    }
}

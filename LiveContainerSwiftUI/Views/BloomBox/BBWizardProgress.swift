import Foundation

/// UI choices only. A checkpoint never proves authentication or permission.
struct BBWizardProgress: Codable, Equatable {
    static let key = "BloomBox.Wizard.Progress.v2"
    enum Step: String, Codable, CaseIterable {
        case welcome, profile, provider, network, account, highlights, ram, jit
        case theme, wifi, alerts, experimental, stores, launcher
        case performance, ready

        // Older checkpoints used separate screens for these choices.
        var page: Self {
            switch self {
            case .ram, .jit: return .performance
            case .network: return .account
            case .alerts, .experimental: return .wifi
            default: return self
            }
        }
    }
    static let guideKey = "BloomBoxBasicGuideStateV2"
    var step = Step.welcome
    var provider: String?
    var setupDeferred: Bool?
    var selectedTheme = "KirbyPink"
    var themeCandidate: String?
    var selectedLauncher = "minimal"
    var autoGameBox = false
    var wifi = true
    var automaticDownloads: Bool?
    var importantAlerts = false
    var experimental = false
    var showBloomCatalog = true
    var showAccretionCatalog = false
    var externalAcknowledged = false

    func save(in defaults: UserDefaults, preview: Bool) {
        guard !preview, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }

    static func restore(from defaults: UserDefaults, preview: Bool, legacy: Bool,
                        savedProvider: String?, supportsBari: Bool) -> Self {
        guard !preview else { return Self() }
        guard let data = defaults.data(forKey: key),
              var result = try? JSONDecoder().decode(Self.self, from: data) else {
            return Self(step: legacy ? .provider : .welcome)
        }
        let legacyProfile = result.step == .profile && result.provider == nil
        if !legacyProfile && ![Step.welcome, .provider].contains(result.step) {
            guard let provider = result.provider, provider == savedProvider,
                  provider == "side" || (provider == "bari" && supportsBari) else {
                return Self(step: .provider)
            }
        }
        if !result.externalAcknowledged { result.showAccretionCatalog = false }
        return result
    }
}

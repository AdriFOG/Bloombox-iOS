import Foundation

@main
struct ProgressTests {
    static func main() {
        let id = "test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: id)!
        defer { defaults.removePersistentDomain(forName: id) }
        func restore(_ provider: String?, preview: Bool = false, legacy: Bool = false, supported: Bool = true) -> BBWizardProgress {
            BBWizardProgress.restore(from: UserDefaults(suiteName: id)!, preview: preview, legacy: legacy,
                                     savedProvider: provider, supportsBari: supported)
        }
        precondition(restore(nil).step == .welcome)
        precondition(restore("side", legacy: true).step == .provider)
        for provider in ["side", "bari"] {
            for step in BBWizardProgress.Step.allCases {
                var state = BBWizardProgress(step: step, provider: provider)
                state.selectedTheme = "YellowBowser"
                state.importantAlerts = true
                state.automaticDownloads = step == .wifi ? true : nil
                state.save(in: defaults, preview: false)
                BBWizardProgress().save(in: defaults, preview: true)
                precondition(restore(provider) == state)
                precondition(restore(provider, preview: true) == BBWizardProgress())
            }
        }
        precondition(restore("side").step == .provider)
        precondition(restore("bari", supported: false).step == .provider)
        for (old, page) in [(BBWizardProgress.Step.jit, BBWizardProgress.Step.performance),
                            (.ram, .performance), (.network, .account), (.experimental, .wifi), (.alerts, .wifi)] {
            let legacy = BBWizardProgress(step: old, provider: "bari")
            legacy.save(in: defaults, preview: false)
            precondition(restore("bari").step.page == page)
        }
        var quick = BBWizardProgress(step: .performance, provider: "side")
        quick.setupDeferred = true
        quick.save(in: defaults, preview: false)
        precondition(restore("side") == quick)
        precondition(restore("bari").step == .provider)
        quick.step = .theme
        quick.themeCandidate = "YellowBowser"
        quick.save(in: defaults, preview: false)
        precondition(restore("side").selectedTheme == "KirbyPink")
        precondition(restore("side").themeCandidate == "YellowBowser")
        var pending = BBWizardProgress(step: .stores, provider: "side")
        pending.showAccretionCatalog = true
        pending.save(in: defaults, preview: false)
        precondition(!restore("side").showAccretionCatalog)
        defaults.set(Data([0]), forKey: BBWizardProgress.key)
        precondition(restore("bari").step == .welcome)
        print("PASS restart on all steps, both providers, preview, consent and corrupt state")
    }
}

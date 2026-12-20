// App-group stand-in. The test driver prepends the actual BloomBoxL10n implementation.
enum LiveContainerPreferencesAdapter {
    static let defaults = UserDefaults(suiteName: "BloomBox.Test." + UUID().uuidString)!
}
let resources = Bundle(path: CommandLine.arguments[1])!
var phoneLanguage: String? = nil
for (choice, phone, expected) in [
    ("en", "es-MX", "My tweaks"), ("es", "en-US", "Mis tweaks"),
    ("system", "es-MX", "Mis tweaks"), ("system", "en-US", "My tweaks")
] {
    phoneLanguage = phone
    LiveContainerPreferencesAdapter.defaults.set(choice, forKey: "BloomBoxPreferredLanguage")
    precondition(BloomBoxL10n.t("Mis tweaks") == expected)
    precondition(BloomBoxL10n.t("Adri’s ROMs") == "Adri’s ROMs")
    let label = "lc.settings.removeCertificate".loc
    precondition(label == (expected == "My tweaks" ? "Remove Certificate" : "Eliminar certificado"))
    precondition("lc.settings.bundleIdMismatch %@ %@".localizeWithFormat("one", "two").contains("two"))
    for key in ["jitlessDiagnose", "silentSwitchApp", "silentOpenWebPage", "dontSign"] {
        precondition(!("lc.settings." + key).loc.hasPrefix("lc."))
    }
    precondition(BloomBoxL10n.isSpanish == (expected == "Mis tweaks"))
}

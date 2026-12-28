// BloomBox-owned strings for the renewal status; no changes to account settings.
private func bbRenewalText(_ en: String, _ es: String, _ pt: String) -> String {
    let language = (Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en").lowercased()
    if language.hasPrefix("es") { return es }
    if language.hasPrefix("pt") { return pt }
    return en
}

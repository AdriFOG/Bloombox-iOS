import SwiftUI

// Only linked into the isolated Review app. No service or provider is invoked.
enum BBSigner {
    case bari
    static let current = BBSigner.bari
    static let supported = true
}

struct BBSigningPanel: View {
    let route: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button("Close " + route) { dismiss() }
            .accessibilityIdentifier("mock." + route)
    }
}

struct ProviderFixture: View {
    init() {
        let offer = BloomProviderPage.shouldOffer
        precondition(!offer(false, true, 0, 500))
        precondition(!offer(true, false, 0, 500))
        precondition(offer(true, true, 0, 500))
        precondition(!offer(true, true, 500, 86899))
        precondition(offer(true, true, 500, 86900))
        precondition(BloomProviderPage.daily.route == "refreshRegistered")
        precondition(BloomProviderPage.catalog("org.example.app")?.absoluteString ==
                     "ashell://baristore%20open%20app.b3JnLmV4YW1wbGUuYXBw")
        precondition(BloomProviderPage.catalog("org.example;test") == nil)
    }

    var body: some View {
        VStack {
            BloomProviderButton(.localIPA, "IPA", "doc")
            BloomProviderButton(.apps, "Apps", "square.grid.2x2")
            BloomProviderButton(.expiry, "Expiry", "calendar")
            BloomProviderButton(.renewal, "Renewal", "arrow.clockwise")
            BloomProviderButton(.memory, "RAM+", "cpu")
        }.padding(20)
    }
}

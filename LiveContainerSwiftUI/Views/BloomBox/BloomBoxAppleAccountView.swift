import SwiftUI

/// Optional first-run handoff. Only SideStore handles login and 2FA.
struct SideStoreWizardStep: View {
    let isPreview: Bool
    let onBack: () -> Void
    let onNext: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "person.crop.circle").font(.largeTitle)
            Text("SideStore").font(.title.bold())
            Text("Inicia sesión en el SideStore incluido en BloomBox. Cuando termines, vuelve a BloomBox para continuar.")
                .multilineTextAlignment(.center)
            SideStoreLink("Iniciar sesión en SideStore", "person.badge.key", .signin)
                .buttonStyle(.borderedProminent).disabled(isPreview)
            Button("Continuar") {
                if !isPreview, #available(iOS 26.0, *) {
                    GuestJITLessSetup.recoverIfMissing()
                }
                onNext()
            }.buttonStyle(.bordered)
            Button("Cambiar firmador", action: onBack)
        }.padding(24)
    }
}

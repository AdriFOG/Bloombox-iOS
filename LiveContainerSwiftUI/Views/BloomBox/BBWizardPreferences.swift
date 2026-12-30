import SwiftUI

struct BBWizardPreferences: View {
    @Binding var progress: BBWizardProgress
    let tint: Color
    let onBack: () -> Void
    let onNext: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("07 / 09").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text("Actualizaciones y avisos").font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 16) {
                    Toggle("Descargar actualizaciones de BloomBox", isOn: Binding(
                        get: { progress.automaticDownloads ?? false },
                        set: { progress.automaticDownloads = $0 }))
                    Toggle("Solo mediante Wi-Fi", isOn: $progress.wifi)
                        .accessibilityIdentifier("bloombox.wizard.preference.wifi")
                    Text("Se aplica a las descargas de BloomBox. Tú decides cuándo instalar.").font(.footnote).foregroundStyle(.secondary)
                    Divider()
                    Toggle("Avisos importantes", isOn: $progress.importantAlerts)
                    Toggle("Avisos de versiones de prueba", isOn: $progress.experimental)
                    Text("Incluye las versiones Beta y Nightly en los avisos de actualización.").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(18).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                Button { onNext() } label: {
                    Text("Continuar").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .accessibilityIdentifier("bloombox.wizard.preference.next")
                Button("Atrás") { onBack() }.frame(maxWidth: .infinity)
            }.padding(22)
        }.tint(tint)
    }
}

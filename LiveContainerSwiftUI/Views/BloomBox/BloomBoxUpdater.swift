import SwiftUI

// Minimal and News use the same presentation state as Settings.
@MainActor final class BloomBoxUpdater: ObservableObject {
    static let shared = BloomBoxUpdater()
    @Published var showPanel = false
    private(set) lazy var installedTag = Bundle.main.object(forInfoDictionaryKey: "BloomBoxReleaseTag") as? String ?? ""
    private(set) lazy var installedCommit = Bundle.main.object(forInfoDictionaryKey: "BloomBoxBuildCommit") as? String ?? ""
    private(set) lazy var installedDate: Date? = {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "BloomBoxBuildDate") as? String else { return nil }
        return ISO8601DateFormatter().date(from: s)
    }()
}

struct BloomBoxUpdateView: View {
    var ownsBackdrop = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("BloomBox Standalone", systemImage: "shippingbox.fill")
                .font(.title2.bold())
            Text(BloomBoxL10n.pick(
                "La instalación, la firma y las actualizaciones se hacen con tu instalador externo de confianza. Esta edición no pide tu cuenta de Apple ni renueva la firma automáticamente.",
                "Use your trusted external installer for installation, signing and updates. This edition does not ask for your Apple Account or renew its signature automatically.",
                useEnglish: BloomBoxL10n.isEnglish))
            Text(BloomBoxL10n.pick(
                "Guarda una copia de tus datos antes de actualizar. Mantén el mismo identificador y equipo de firma. No desinstales la app para actualizar.",
                "Back up your data before updating. Keep the same bundle identifier and signing team. Do not uninstall the app to update.",
                useEnglish: BloomBoxL10n.isEnglish))
                .font(.callout).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding()
    }
}

struct BloomBoxUpdateBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let symbols = ["flower", "arrow.down.circle", "gearshape", "sparkles", "shippingbox", "heart", "gamecontroller", "music.note"]
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            Canvas { context, size in
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 80)
                for index in 0..<24 {
                    let x = CGFloat((index * 137) % 100) / 100 * size.width
                    let position = (Double(index * 53 % 100) / 100 + time / 80).truncatingRemainder(dividingBy: 1)
                    let y = CGFloat(position) * size.height
                    context.draw(Text(Image(systemName: symbols[index % symbols.count])).font(.system(size: 20 + CGFloat(index % 4) * 7)).foregroundColor(.purple.opacity(0.12)), at: CGPoint(x: x, y: y))
                }
            }
        }.background(Color.black.opacity(0.92)).allowsHitTesting(false).accessibilityHidden(true)
    }
}

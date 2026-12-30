import Foundation
import SwiftUI

// This preference routes UI only. It is never permission to use an identity.
enum BBSigner: String, CaseIterable, Identifiable {
    case bari, side
    static let key = "BloomBox.Signing.Provider.v1"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bari: return BloomBoxL10n.isEnglish ? "BariStore (Recommended)" : "BariStore (Recomendado)"
        case .side: return "SideStore (Legacy)"
        }
    }
    static var supported: Bool {
        if #available(iOS 17.4, *) { return true }
        return false
    }
    static var saved: Self? {
        UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:))
    }
    // Before explicit consent, existing installations keep their original routes.
    static var current: Self { saved ?? .side }
    static func choose(_ signer: Self) {
        UserDefaults.standard.set(signer.rawValue, forKey: key)
    }
}

struct BBSignerChoices: View {
    @Binding var selection: BBSigner
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(BBSigner.allCases) { option in
                Button {
                    selection = option
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: selection == option ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(Color.accentColor)
                        Text(option.title).foregroundStyle(.primary)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(option == .bari && !BBSigner.supported)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
                .accessibilityIdentifier("bloombox.signer." + option.rawValue)
            }
            Text(BBSigner.supported
                ? "Se usará para nuevas instalaciones en iOS. Las apps existentes se renuevan con su firmador original. Cambiar esta opción conserva los certificados y la firma sin JIT."
                : "BariStore requiere iOS 17.4 o posterior.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct BBSignerSettings: View {
    @AppStorage(BBSigner.key) private var choice = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Firmador", systemImage: "signature").font(.headline)
            if choice.isEmpty {
                Text("Elige el firmador que quieres usar. Mientras tanto se conserva el modo anterior.")
                    .font(.callout)
            }
            BBSignerChoices(selection: Binding(
                get: { BBSigner(rawValue: choice) ?? .side },
                set: { choice = $0.rawValue }))
            if choice == BBSigner.bari.rawValue {
                Divider()
                BBSigningAccess()
            }
        }.padding(16)
    }
}

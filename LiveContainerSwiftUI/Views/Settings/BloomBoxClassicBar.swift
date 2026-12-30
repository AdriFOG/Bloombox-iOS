import Foundation

struct BloomClassicPreferences: Codable, Equatable {
    static let key = "BloomBox.ClassicHandle.v1"
    static let changed = Notification.Name("BloomBox.ClassicHandleChanged")
    enum ColorChoice: String, Codable { case white, black, blue }
    var color: ColorChoice = .white
    var sensitivity = 2
    var opacity = 0.58
    var duration: Double { [0.66, 0.50, 0.38, 0.24, 0.16][min(4, max(0, sensitivity))] }
    var alpha: Double { opacity.isFinite ? min(1, max(0.18, opacity)) : 0.58 }

    static func load(_ defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key), data.count <= 1024,
              var result = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        result.opacity = result.alpha
        result.sensitivity = min(4, max(0, result.sensitivity))
        return result
    }

    func save(_ defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
}

#if canImport(UIKit)
import SwiftUI
import UIKit

private extension BloomClassicPreferences {
    var mark: UIColor {
        let base: UIColor
        switch color {
        case .white: base = .white
        case .black: base = .black
        case .blue: base = .systemBlue
        }
        return base.withAlphaComponent(CGFloat(alpha))
    }
}

@objc(BloomClassicBar)
public final class BloomClassicBar: NSObject {
    // Only change the existing mark and recognizer. Keep all hit targets and safe areas.
    @MainActor @objc(applyToMark:gesture:)
    public static func apply(to mark: UIView, gesture: UILongPressGestureRecognizer) {
        let values = BloomClassicPreferences.load(LiveContainerPreferencesAdapter.defaults)
        mark.backgroundColor = values.mark
        gesture.minimumPressDuration = values.duration
    }
}

enum BloomClassicHitboxDiagnostics {
    static let key = "BloomBox.ClassicHandle.ShowHitboxes"
    static let changed = Notification.Name("BloomBox.ClassicHandleHitboxesChanged")
}

extension BloomClassicBar {
    @MainActor @objc(hitboxesEnabled)
    public static func hitboxesEnabled() -> Bool {
        LiveContainerPreferencesAdapter.defaults.bool(forKey: BloomClassicHitboxDiagnostics.key)
    }
}

struct BloomClassicExperimentsHeading: View {
    @AppStorage(BloomClassicHitboxDiagnostics.key, store: LiveContainerPreferencesAdapter.defaults)
    private var showHitboxes = false
    @State private var revealed = false

    private func tr(_ es: String, _ en: String, _ pt: String) -> String {
        if BloomBoxL10n.isBrazilianPortuguese { return pt }
        return BloomBoxL10n.isEnglish ? en : es
    }

    var body: some View {
        Label("Experimentos · Funciones avanzadas", systemImage: "flask.fill")
            .font(.headline)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 1) { revealed = true }
            .accessibilityAction(named: Text(tr("Mostrar diagnóstico", "Show diagnostics", "Mostrar diagnóstico"))) {
                revealed = true
            }
        if revealed || showHitboxes {
            Toggle(tr("Ver zonas táctiles de la barrita", "Show classic bar hitboxes",
                      "Ver áreas de toque da barra clássica"), isOn: $showHitboxes)
                .accessibilityIdentifier("bloombox.experiments.classic-bar.hitboxes")
                .onChange(of: showHitboxes) { _ in
                    NotificationCenter.default.post(name: BloomClassicHitboxDiagnostics.changed, object: nil)
                }
            Text(tr(
                "Cian: barrita. Verde: botón listo. Ámbar: botón aún inactivo.",
                "Cyan: handle. Green: button ready. Amber: button not yet active.",
                "Ciano: barra. Verde: botão pronto. Âmbar: botão ainda inativo."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct BloomBoxClassicBarSettings: View {
    @State private var values = BloomClassicPreferences.load(LiveContainerPreferencesAdapter.defaults)
    @State private var demoOpen = true
    @State private var held = false

    var body: some View {
        BloomSettingsForm {
            Section {
                VStack(spacing: 4) {
                    HStack(spacing: 14) {
                        ForEach(["house.fill", "arrow.up.left.and.arrow.down.right", "square.stack.fill"], id: \.self) { icon in
                            Image(systemName: icon).foregroundStyle(.white)
                                .frame(width: 44, height: 44).background(.ultraThinMaterial, in: Circle())
                        }
                    }.opacity(demoOpen ? 1 : 0).accessibilityHidden(true)
                    Capsule().fill(Color(uiColor: values.mark))
                        .frame(width: 38, height: 7).offset(y: -4)
                        .frame(width: 86, height: 48).contentShape(Rectangle())
                        .onLongPressGesture(minimumDuration: values.duration, maximumDistance: 16) { held = true }
                        .onTapGesture { demoOpen.toggle(); held = false }
                        .accessibilityLabel(BloomBoxL10n.t("Probar barrita"))
                        .accessibilityAddTraits(.isButton)
                    Text(BloomBoxL10n.t(held ? "Lista para mover" : "Toca o mantén pulsada la barrita"))
                        .font(.caption).foregroundStyle(.white)
                }
                .padding(12).frame(maxWidth: .infinity)
                .background(LinearGradient(colors: [.indigo, .gray], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 18))
            }
            Section {
                Picker(BloomBoxL10n.t("Apariencia"), selection: $values.color) {
                    Text(BloomBoxL10n.t("Blanca")).tag(BloomClassicPreferences.ColorChoice.white)
                    Text(BloomBoxL10n.t("Negra")).tag(BloomClassicPreferences.ColorChoice.black)
                    Text(BloomBoxL10n.t("Azul")).tag(BloomClassicPreferences.ColorChoice.blue)
                }
                HStack {
                    Text(BloomBoxL10n.t("Opacidad"))
                    Spacer()
                    Text(values.alpha, format: .percent.precision(.fractionLength(0)))
                }
                Slider(value: $values.opacity, in: 0.18...1, step: 0.01)
                    .accessibilityLabel(BloomBoxL10n.t("Opacidad"))
                HStack {
                    Text(BloomBoxL10n.t("Sensibilidad al mantener pulsado"))
                    Spacer()
                    Text("\(Int((values.duration * 1000).rounded())) ms").monospacedDigit()
                }
                Slider(value: Binding(get: { Double(values.sensitivity) },
                                      set: { values.sensitivity = Int($0.rounded()) }), in: 0...4, step: 1)
                    .accessibilityLabel(BloomBoxL10n.t("Sensibilidad al mantener pulsado"))
                Text(BloomBoxL10n.t("A mayor sensibilidad, menos tiempo para mover la barra. Un toque abre los tres botones."))
                    .font(.footnote).foregroundStyle(.secondary)
                Button(BloomBoxL10n.t("Restablecer")) { values = .init(); demoOpen = true; held = false }
            }
        }
        .navigationTitle(BloomBoxL10n.t("Barrita clásica"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: values) { value in
            value.save(LiveContainerPreferencesAdapter.defaults)
            held = false
        }
    }
}
#endif

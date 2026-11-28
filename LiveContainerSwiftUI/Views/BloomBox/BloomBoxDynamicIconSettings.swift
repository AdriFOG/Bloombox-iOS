import SwiftUI
import UIKit

@MainActor
final class BloomBoxDynamicIconController: ObservableObject {
    static let shared = BloomBoxDynamicIconController()
    private static let key = "BloomBoxDynamicIconModeV1"
    @Published private(set) var mode: BloomBoxDynamicIconMode
    @Published private(set) var failure: String?
    private var configured: Bool
    private var active = false
    private var inFlight = false
    private var failedMode: BloomBoxDynamicIconMode?
    private var boundaryTask: Task<Void, Never>?

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.key).flatMap(BloomBoxDynamicIconMode.init(rawValue:))
        configured = saved != nil
        mode = saved ?? .original
    }

    func select(_ choice: BloomBoxDynamicIconMode) {
        configured = true
        mode = choice
        UserDefaults.standard.set(choice.rawValue, forKey: Self.key)
        failedMode = nil
        failure = nil
        refresh()
    }

    func setActive(_ value: Bool) {
        active = value
        if value { refresh() }
        else { boundaryTask?.cancel(); boundaryTask = nil }
    }

    func refresh() {
        boundaryTask?.cancel()
        boundaryTask = nil
        guard active, configured else { return }
        let now = Date()
        let desired = mode.resolved(at: now)
        if mode == .automatic, let next = BloomBoxDynamicIconMode.nextBoundary(after: now) {
            let delay = UInt64(max(1, next.timeIntervalSince(now)) * 1_000_000_000)
            boundaryTask = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: delay) }
                catch { return }
                self?.refresh()
            }
        }
        let app = UIApplication.shared
        guard app.applicationState == .active, !inFlight else { return }
        guard app.supportsAlternateIcons else {
            failure = BloomBoxL10n.t("Este dispositivo no admite iconos alternativos.")
            return
        }
        guard app.alternateIconName != desired.iconName else {
            failedMode = nil
            failure = nil
            return
        }
        guard failedMode != desired else { return }
        inFlight = true
        app.setAlternateIconName(desired.iconName) { [weak self] error in
            let message = error?.localizedDescription
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight = false
                self.failure = message
                self.failedMode = message == nil ? nil : desired
                // A selection may have changed while UIKit was showing its alert.
                if self.mode.resolved(at: Date()) != desired { self.refresh() }
            }
        }
    }
}

@MainActor
struct BloomBoxDynamicIconSettings: View {
    @ObservedObject private var controller = BloomBoxDynamicIconController.shared
    private func label(_ mode: BloomBoxDynamicIconMode) -> String {
        switch mode {
        case .original: return BloomBoxL10n.t("Original")
        case .automatic: return BloomBoxL10n.t("Automático")
        case .morning: return BloomBoxL10n.t("Mañana")
        case .afternoon: return BloomBoxL10n.t("Tarde")
        case .night: return BloomBoxL10n.t("Noche")
        }
    }

    private func symbol(_ mode: BloomBoxDynamicIconMode) -> String {
        switch mode {
        case .original: return "app"
        case .automatic: return "clock"
        case .morning: return "sun.max.fill"
        case .afternoon: return "sunset.fill"
        case .night: return "moon.stars.fill"
        }
    }

    var body: some View {
        Form {
            Section {
                ForEach(BloomBoxDynamicIconMode.allCases) { mode in
                    Button {
                        controller.select(mode)
                    } label: {
                        HStack {
                            Label(label(mode), systemImage: symbol(mode))
                                .foregroundStyle(Color.primary)
                            Spacer()
                            if controller.mode == mode {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(controller.mode == mode ? .isSelected : [])
                }
            } footer: {
                Text(BloomBoxL10n.t("El modo automático usa la hora local al abrir BloomBox y mientras está activo. iOS puede mostrar un aviso; no se garantiza el cambio con la app cerrada."))
            }
            Section {
                Label("06:00–11:59", systemImage: "sun.max.fill")
                Label("12:00–18:59", systemImage: "sunset.fill")
                Label("19:00–05:59", systemImage: "moon.stars.fill")
            }
            if let failure = controller.failure {
                Section {
                    Text(failure).foregroundStyle(Color.red)
                    Button(BloomBoxL10n.t("Reintentar")) { controller.select(controller.mode) }
                }
            }
        }
        .navigationTitle(BloomBoxL10n.t("Iconos dinámicos"))
    }
}

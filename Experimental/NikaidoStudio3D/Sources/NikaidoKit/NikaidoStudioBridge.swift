// SPDX-License-Identifier: AGPL-3.0-only
// UI-to-engine boundary: the 3D interface never talks to GameController
// or LiveProcess directly. BloomBox provides closures to its existing host.
import Foundation
import Combine

public struct NikaidoStudioDeviceState: Equatable {
    public var connected: Bool
    public var name: String
    public var battery: String
    public var effectsActive: Bool
    public var supportsLight: Bool
    public var message: String

    public init(connected: Bool = false, name: String = "Sin control",
                battery: String = "—", effectsActive: Bool = false,
                supportsLight: Bool = false, message: String = "Vista previa") {
        self.connected = connected
        self.name = name
        self.battery = battery
        self.effectsActive = effectsActive
        self.supportsLight = supportsLight
        self.message = message
    }
}

@MainActor
public final class NikaidoStudioBridge: ObservableObject {
    @Published public private(set) var device = NikaidoStudioDeviceState()
    public let initialProfile: NikaidoStudioProfile
    public let usesDemoStorage: Bool
    public let hasActivationButton: Bool

    private let onStart: () -> Void
    private let onStop: () -> Void
    private let onApply: (NikaidoStudioProfile) -> Void
    private let onActivationChange: (Bool) -> Void
    private let loadProfilesAction: () -> [NikaidoSavedProfile]
    private let saveProfilesAction: ([NikaidoSavedProfile]) -> Void
    private var demoSubscription: AnyCancellable?

    // For BloomBox: pass engine adapters here, with NO second GameController
    // instance/timer. Call updateDeviceState when the host's status changes.
    public init(
        initialProfile: NikaidoStudioProfile,
        usesDemoStorage: Bool = false,
        hasActivationButton: Bool = false,
        onStart: @escaping () -> Void = {},
        onStop: @escaping () -> Void = {},
        onApply: @escaping (NikaidoStudioProfile) -> Void,
        onActivationChange: @escaping (Bool) -> Void = { _ in },
        loadProfiles: @escaping () -> [NikaidoSavedProfile] = { [] },
        saveProfiles: @escaping ([NikaidoSavedProfile]) -> Void = { _ in }
    ) {
        self.initialProfile = initialProfile.sanitized()
        self.usesDemoStorage = usesDemoStorage
        self.hasActivationButton = hasActivationButton
        self.onStart = onStart
        self.onStop = onStop
        self.onApply = onApply
        self.onActivationChange = onActivationChange
        self.loadProfilesAction = loadProfiles
        self.saveProfilesAction = saveProfiles
    }

    public func start() { onStart(); onApply(initialProfile) }
    public func stop() { onStop() }
    public func apply(_ p: NikaidoStudioProfile) { onApply(p.sanitized()) }

    public func toggleActive() {
        guard hasActivationButton && device.connected else { return }
        onActivationChange(!device.effectsActive)
    }

    public func updateDeviceState(_ next: NikaidoStudioDeviceState) {
        if device != next { device = next }
    }

    public func loadProfiles() -> [NikaidoSavedProfile] { loadProfilesAction() }
    public func saveProfiles(_ list: [NikaidoSavedProfile]) {
        saveProfilesAction(Array(list.prefix(20)))
    }

    // Standalone testing factory. This is NOT used by BloomBox.
    public static func demo() -> NikaidoStudioBridge {
        let driver = NikaidoControllerDriver()
        let bridge = NikaidoStudioBridge(
            initialProfile: NikaidoStudioProfile.load(),
            usesDemoStorage: true,
            hasActivationButton: true,
            onStart: { driver.start() },
            onStop: { driver.close() },
            onApply: { driver.setProfile($0) },
            onActivationChange: { enabled in
                if enabled { driver.activate() } else { driver.deactivate() }
            },
            loadProfiles: { NikaidoSavedProfile.loadAll() },
            saveProfiles: { NikaidoSavedProfile.saveAll($0) }
        )
        func currentStatus() -> NikaidoStudioDeviceState {
            NikaidoStudioDeviceState(
                connected: driver.connected,
                name: driver.name,
                battery: driver.battery,
                effectsActive: driver.active && driver.connected,
                supportsLight: driver.supportsLight,
                message: driver.status
            )
        }
        bridge.updateDeviceState(currentStatus())
        bridge.demoSubscription = driver.objectWillChange.sink { [weak bridge, weak driver] _ in
            // @Published sends willChange before setting a new value.
            // Read after the notification to avoid displaying stale status.
            Task { @MainActor [weak bridge, weak driver] in
                guard let driver else { return }
                bridge?.updateDeviceState(NikaidoStudioDeviceState(
                    connected: driver.connected,
                    name: driver.name,
                    battery: driver.battery,
                    effectsActive: driver.active && driver.connected,
                    supportsLight: driver.supportsLight,
                    message: driver.status
                ))
            }
        }
        return bridge
    }
}

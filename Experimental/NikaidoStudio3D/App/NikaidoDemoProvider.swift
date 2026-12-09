// SPDX-License-Identifier: AGPL-3.0-only
// Only the standalone test app owns a GameController driver.
// The production NikaidoKit library has no dependency on this class.
import SwiftUI
import Combine
import NikaidoKit

@MainActor
final class NikaidoDemoProvider: ObservableObject {
    let bridge: NikaidoStudioBridge
    private let driver: NikaidoControllerDriver
    private var subscription: AnyCancellable?

    init() {
        let hardware = NikaidoControllerDriver()
        driver = hardware
        bridge = NikaidoStudioBridge(
            initialProfile: .load(),
            usesDemoStorage: true,
            hasActivationButton: true,
            onStart: { hardware.start() },
            onStop: { hardware.close() },
            onApply: { hardware.setProfile($0) },
            onActivationChange: { active in
                if active { hardware.activate() } else { hardware.deactivate() }
            },
            loadProfiles: { NikaidoSavedProfile.loadAll() },
            saveProfiles: { NikaidoSavedProfile.saveAll($0) }
        )
        syncStatus()
        subscription = hardware.objectWillChange.sink { [weak self] _ in
            // ObservableObject sends willChange before property mutation.
            Task { @MainActor [weak self] in self?.syncStatus() }
        }
    }

    private func syncStatus() {
        bridge.updateDeviceState(NikaidoStudioDeviceState(
            connected: driver.connected,
            name: driver.name,
            battery: driver.battery,
            effectsActive: driver.active && driver.connected,
            supportsLight: driver.supportsLight,
            message: driver.status
        ))
    }
}

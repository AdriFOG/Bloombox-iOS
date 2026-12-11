import Foundation

/// Host-specific window ownership check for Nikaido Studio.
/// Keep MultitaskManager out of the portable GameBox UI.
@MainActor
enum BloomBoxNikaidoGuestWindowAdapter {
    static func isUsing(container: String) -> Bool {
        !container.isEmpty && MultitaskManager.isUsing(container: container)
    }
}

"""Exercise the production single-target retry paths with a local signer double."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
adapter = (root / "LiveContainerSwiftUI/Views/BloomBoxAdapters/BloomBoxAppleAccountAdapter.swift").read_text()
policy = adapter[adapter.index("@MainActor\nenum BloomSignVPNRecovery {"):adapter.index("/// Local, non-secret receipt")]
fixture = """
import Foundation
enum UIApplication {
    enum State { case active, background }
    static let shared = UIApplication.self
    static var applicationState = State.active
}
enum BloomBoxAutoRenewal { static let tunnelPresent = true }
enum BloomBoxAutomaticPolicy {
    static let renewalKey = "host"
    static func enabled(_ key: String) -> Bool { hostEnabled }
    static var hostEnabled = true
}
struct BloomSignPublishedApps {
    struct App { let id = "target"; var expiration = Date(timeIntervalSince1970: 100); var isActive = true }
    var apps = [App()]
}
enum BloomSignEmbeddedStatusAdapter {
    static var snapshot = BloomSignPublishedApps()
    static func readPublishedApps() -> BloomSignPublishedApps? { snapshot }
}
enum BloomSignPreferencesAdapter {
    enum Key { case localVPN }
    struct Status { let value = true, known = true, pending = false, signer = true }
    static func status(_ key: Key) -> Status { Status() }
    static func pairingStatus() -> Status { Status() }
    static func set(_ key: Key, value: Bool) throws { fatalError() }
}
@MainActor enum BloomSignSourceAdapter {
    static var calls = 0, mode = ""
    static let available = true
    static func applyPreferences() async throws {
        await Task.yield()
        switch mode {
        case "expiryChanged": BloomSignEmbeddedStatusAdapter.snapshot.apps[0].expiration.addTimeInterval(100)
        case "inactive": BloomSignEmbeddedStatusAdapter.snapshot.apps[0].isActive = false
        case "cancel": withUnsafeCurrentTask { $0?.cancel() }
        case "background": UIApplication.applicationState = .background
        case "disabled": BloomBoxAutomaticPolicy.hostEnabled = false
        default: break
        }
    }
    static func manage(id: UUID, action: String, target: String, progress: (Double) -> Void = { _ in }) async throws -> Bool {
        precondition(target == "target")
        calls += 1
        if calls == 1 {
            throw NSError(domain: "BloomSignSource", code: 1, userInfo: [NSLocalizedDescriptionKey:
                mode == "other" ? "account" : "vpn-connection"])
        }
        return true
    }
}
@main struct Check {
    @MainActor static func main() async {
        var failed = 0
        for host in [false, true] {
            let scenarios = ["stable", "expiryChanged", "inactive", "cancel", "background", "other"]
            for mode in scenarios + (host ? ["disabled"] : []) {
                BloomBoxAutomaticPolicy.hostEnabled = true
                BloomSignEmbeddedStatusAdapter.snapshot = .init()
                UIApplication.applicationState = .active
                BloomSignSourceAdapter.calls = 0
                BloomSignSourceAdapter.mode = mode
                let task = Task { @MainActor in
                    let expiry = BloomSignEmbeddedStatusAdapter.snapshot.apps[0].expiration
                    if host { try await BloomSignVPNRecovery.renewHost(id: UUID(), bundle: "target", expiration: expiry) }
                    else { try await BloomSignVPNRecovery.renewApp(id: UUID(), bundle: "target", expiration: expiry) }
                }
                let success = (try? await task.value) != nil
                if success != (mode == "stable") || BloomSignSourceAdapter.calls != (mode == "stable" ? 2 : 1) {
                    print("FAIL", host ? "host" : "app", mode, BloomSignSourceAdapter.calls)
                    failed += 1
                }
            }
        }
        if failed > 0 { exit(1) }
        print("PASS: 13 single-target retry cases after local VPN repair")
    }
}
"""
with tempfile.TemporaryDirectory() as tmp:
    source = Path(tmp) / "Retry.swift"
    source.write_text(fixture + policy)
    subprocess.run(["swiftc", "-parse-as-library", source, "-o", Path(tmp)/"retry"], check=True)
    subprocess.run([Path(tmp)/"retry"], check=True)

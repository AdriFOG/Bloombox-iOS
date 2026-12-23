"""Contract tests for BloomBox's safe Local VPN Auto Fix."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
worker = (ROOT / "ShareExtension/BloomBoxJITWorker.swift").read_text()
setup = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxJITSetup.swift").read_text()
coordinator = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxJITCoordinator.swift").read_text()

# Do not discard a working, saved manual RemotePairing port.
assert 'if let savedPort {' in worker
assert worker.index('if let savedPort {') < worker.index('if EndpointProbe.failureReason(address: config.deviceAddress, port: config.rsdPort')
assert 'manual, reachable' in worker
assert 'No verified replacement endpoint' in worker
assert 'config.rsdPort = savedPort' in worker

# Only use a replacement that has been verified on our own local VPN endpoint.
assert 'if EndpointProbe.failureReason(address: config.deviceAddress, port: config.rsdPort, timeout: 1.2) == nil' in worker
assert 'for port in candidates where port != config.rsdPort' in worker
assert 'if EndpointProbe.failureReason(address: config.deviceAddress, port: port, timeout: 0.8) == nil' in worker
assert 'config.rsdPort = port' in worker
assert 'UserDefaults.standard.set' not in worker
assert 'pairingURL' not in worker

# Auto Fix only starts a real preparation and does not change the manual port or VPN.
section = setup[setup.index('Label(words("LocalDevVPN o Clash Mi + Loopback"'):setup.index('header: {\n                    Text(words("VPN local y Auto Fix"')]
assert 'perform("prepare")' in section
assert 'remotePortOverride =' not in section
assert 'automaticPairing =' not in section
assert '.disabled(session.busy || !hasPairing)' in section
assert 'bloombox.jit.vpnAutoFix' in section
assert 'https://iamgasgass.github.io/iLoaderX/loopback.html' in section
assert '10.7.0.1' in section and '49152' in section
assert 'Clash Mi' in coordinator
print("PASS: Local VPN Auto Fix respects saved settings, pairing and reachable endpoints")

# Signing Auto Fix must be separate from JIT and preserve the working
# automatic host-renewal guard, account, signed dates and pairing.
account_view = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxAppleAccountView.swift").read_text()
signing_adapter = (ROOT / "LiveContainerSwiftUI/Views/BloomBoxAdapters/BloomBoxAppleAccountAdapter.swift").read_text()
signing_fix = account_view[account_view.index("private func repairLocalVPNForSigning()"):account_view.index("private func performApply(pairing: Bool")]
assert 'BloomSignPreferencesAdapter.set(.localVPN, value: true)' in signing_fix
assert 'BloomSignSourceAdapter.applyPreferences()' in signing_fix
assert 'verified.value && verified.known && !verified.pending' in signing_fix
assert 'BloomSignSourceAdapter.manage(' not in signing_fix
assert 'importPairing' not in signing_fix
assert 'remove' not in signing_fix
assert 'bloombox.signing.vpnAutoFix' in account_view
assert 'BloomSignNativePreferencesView(' in account_view
assert 'https://iamgasgass.github.io/iLoaderX/loopback.html' in account_view
assert '10.7.0.1' in account_view and '49152' in account_view
renew = signing_adapter[signing_adapter.index("final class BloomBoxAutoRenewal"):]
for guard in ('Self.tunnelPresent', 'BloomSignPreferencesAdapter.pairingStatus().signer',
              'BloomSignPreferencesAdapter.status(.localVPN).value',
              'BloomBoxAutomaticPolicy.needsRenewal',
              'BloomSignVPNRecovery.renewHost(',
              'updated.map { $0.isActive && $0.expiration > likelyHost.expiration }'):
    assert guard in renew, guard
print("PASS: signing VPN Auto Fix preserves BloomBox automatic renewal controls")

# Typed VPN errors are the only auto-retry trigger; no internet/account errors.
source_engine = (ROOT / "Vendor/BloomSign/BloomSignEngineV1.swift").read_text()
assert "private static func isLocalVPNConnectivityFailure(_ error: Error)" in source_engine
classification = source_engine.split("private static func isLocalVPNConnectivityFailure(", 1)[1].split("private static func refresh(", 1)[0]
assert "case .noVPN, .invalidVPN:" in classification
assert "case .noDevice, .notReachable:" in classification
assert "return UserDefaults.standard.useLocalVPN" in classification
assert "default:" in classification and "return false" in classification
assert 'completion(Self.isLocalVPNConnectivityFailure(error)' in source_engine
assert source_engine.count('"vpn-connection"') >= 2

recovery = signing_adapter.split("enum BloomSignVPNRecovery {", 1)[1].split("/// Local, non-secret receipt", 1)[0]
assert 'value.domain == "BloomSignSource"' in recovery
assert 'value.localizedDescription == "vpn-connection"' in recovery
assert "BloomBoxAutoRenewal.tunnelPresent" in recovery
assert "BloomSignPreferencesAdapter.pairingStatus().signer" in recovery
assert "app.expiration == expiration" in recovery
assert "before.count == after.count" in recovery
assert "after.contains { $0.id == old.id && $0.expiration == old.expiration }" in recovery
assert 'BloomSignPreferencesAdapter.set(.localVPN, value: true)' in recovery
assert 'BloomSignSourceAdapter.applyPreferences()' in recovery
assert "confirmed.value && confirmed.known && !confirmed.pending" in recovery
assert "importPairing" not in recovery and "removeItem" not in recovery
assert "remotePairingPort" not in recovery and "TunnelOverridePeerIp" not in recovery
assert recovery.count('action: "app-refresh"') == 2
assert recovery.count('action: "app-refresh-host"') == 2
assert 'canRetryApp(error, bundle: bundle, expiration: expiration)' in recovery
assert 'canRetryBatch(error, baseline: originalSnapshot)' in signing_adapter
assert 'let originalSnapshot = BloomSignEmbeddedStatusAdapter.readPublishedApps()' in signing_adapter
batch = signing_adapter.split("static func renewDirectly(", 1)[1].split("static func openRenewal(", 1)[0]
repair = batch.index("try await BloomSignVPNRecovery.repairConnection()")
assert "canRetryBatch(error, baseline: originalSnapshot)" in batch[:repair]
after = batch[repair:]
assert after.index("try Task.checkCancellation()") < after.index("canRetryBatch(error, baseline: originalSnapshot)") < after.index("try await BloomSignSourceAdapter.refresh(progress: progress)")
assert "UIApplication.shared.applicationState == .active" in after
assert "BloomSignVPNRecovery.renewHost(" in signing_adapter
assert "BloomSignVPNRecovery.renewApp(" in account_view
print("PASS: typed VPN failure triggers one safe automatic renewal retry")

# Opt-in native companion renewal must remain outside the frozen signer and use the
# existing validated per-app refresh, never batch-refresh all or issue a host request.
contracts = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxIntegrationContracts.swift").read_text()
assert 'static let appRenewalKey = "BloomBoxAutoRenewAppsV1"' in contracts
assert 'selected.contains($0.id)' in contracts
assert 'app.isActive && app.id != currentHostID && BloomSignAppAction.permits(app.id)' in contracts
assert 'needsRenewal($0.expiration, now: now)' in contracts
assert 'BloomBoxAutomaticPolicy.dueApps' in renew
assert 'selectedApps.contains(candidate.id)' in renew
assert 'BloomSignEmbeddedStatusAdapter.readPublishedApps()' in renew
assert 'shouldAttempt(candidate.id)' in renew
assert 'BloomSignVPNRecovery.renewApp(id: id, bundle: app.id, expiration: app.expiration)' in renew
assert 'updated.map { $0.isActive && $0.expiration > app.expiration }' in renew
assert renew.index('await renewCompanion(app)') < renew.index('await renewHost(bundle:')
assert 'cancelUnexpectedPrompts(id)' in renew
assert 'Toggle(isOn: app.id == hostID ? $automaticHostRenewal : Binding(' in account_view
assert 'autoRenewal.setAutomaticRenewal($0, for: app)' in account_view
assert 'if dashboard && app.isActive && BloomSignSourceAdapter.available' in account_view
print("PASS: per-app opt-in, foreground guards, cooldown, exact target and verified renewal.")

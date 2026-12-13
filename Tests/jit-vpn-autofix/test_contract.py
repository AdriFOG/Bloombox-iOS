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
              'BloomSignSourceAdapter.manage(id: id, action: "app-refresh-host"',
              'updated.map { $0.isActive && $0.expiration > likelyHost.expiration }'):
    assert guard in renew, guard
print("PASS: signing VPN Auto Fix preserves BloomBox automatic renewal controls")

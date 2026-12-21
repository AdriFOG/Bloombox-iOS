"""Verify login routing and the absence of credential/signing operations in the probe."""
import importlib.util
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
VENDOR = ROOT / "Vendor/BloomSign"


class ServerAvailability(unittest.TestCase):
    def test_scoped_transport(self):
        code = (VENDOR / "BloomBoxServerAvailability.swift").read_text()
        for marker in ['config.urlCredentialStorage = nil', 'config.httpCookieStorage = nil',
                       'request.httpMethod = "HEAD"', 'completionHandler(nil)',
                       'config.timeoutIntervalForResource = 2',
                       'candidates.prefix(4)', 'result.count == 4',
                       'input.user == nil', 'Task.isCancelled']:
            self.assertIn(marker, code)
        for marker in ['login(', '/v3/', 'AppleAPI', 'adi.pb', 'UserDefaults',
                       'Authorization', 'httpBody', 'SecTrustSet']:
            self.assertNotIn(marker, code)

    def test_both_login_entry_points_only_offer_network_diagnostics(self):
        recovery = (VENDOR / "BloomBoxLoginRecovery.swift").read_text()
        host = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxAppleAccountView.swift").read_text()
        self.assertIn('recovery == .serviceUnavailable || recovery == .timedOut', recovery)
        self.assertIn('bloomBoxOpenLoginRecoverySettings(servers: true)', recovery)
        self.assertIn('recovery == .unavailable || recovery == .timedOut', host)
        self.assertIn('recoverySettingsMode = "anisette"', host)
        self.assertIn('recoverySettingsMode = "customizations"', host)


def check_pinned_source(source):
    spec = importlib.util.spec_from_file_location("recovery", VENDOR / "apply-login-recovery.py")
    recovery = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(recovery)
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        for path in (recovery.AUTH, recovery.NATIVE, recovery.SETTINGS, recovery.SERVER_LIST):
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source / path, root / path)
        with (root / recovery.NATIVE).open("a") as output:
            for name in ("BloomSignEngineV1.swift", "BloomSignAuthHandler.swift"):
                output.write((VENDOR / name).read_text())
        recovery.patch(root)
        servers = (root / recovery.SERVER_LIST).read_text()
        assert servers.count("BloomBoxServerAvailabilityPanel(candidates:") == 1
        assert "viewModel.items.filter { !$0.isHidden }" in servers
        assert 'UserDefaults.standard.menuAnisetteURL = item.address' in servers
        try:
            recovery.patch(root)
        except ValueError:
            pass
        else:
            raise AssertionError("Pinned patch applied twice")


if __name__ == "__main__":
    if len(sys.argv) > 1:
        check_pinned_source(Path(sys.argv.pop(1)))
    unittest.main()

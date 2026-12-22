"""Static contract checks only: run the on-device test before graduating."""
from pathlib import Path
import ast
import importlib.util
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "Scripts/apply-cellular-renewal-prototype.py"
spec = importlib.util.spec_from_file_location("patch_cellular", SCRIPT)
patch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(patch)

class PrototypeContract(unittest.TestCase):
    def test_exact_anchors_and_reject_drift(self):
        tree = ast.parse(SCRIPT.read_text())
        edits = [n for n in ast.walk(tree) if isinstance(n, ast.Call)
                 and isinstance(n.func, ast.Name) and n.func.id == "edit"]
        self.assertEqual(len(edits), 2)
        with tempfile.TemporaryDirectory() as path:
            root = Path(path)
            for node in edits:
                name, before, after = (ast.literal_eval(n) for n in node.args[1:])
                f = root / name
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_text(before)
            patch.apply(root)
            for node in edits:
                name, before, after = (ast.literal_eval(n) for n in node.args[1:])
                self.assertEqual((root / name).read_text(), after)
            with self.assertRaises(SystemExit):
                patch.apply(root)

    def test_profile_only(self):
        script = SCRIPT.read_text()
        handler = (ROOT / "Vendor/BloomSign/BloomSignInstallHandler.swift").read_text()
        self.assertIn("case .refresh = operations[0]", script)
        self.assertIn("try await ensureMinimuxerReady()", script)
        self.assertIn("appBundle.appExtensions.isEmpty", script)
        self.assertIn("mainProfile.expirationDate > record.expirationDate", script)
        self.assertIn("installProvisioningProfiles(mainProfile.data)", script)
        self.assertIn('ask(kind: "cellular-local-phase"', handler)
        self.assertIn("guard app.isActive, app.expirationDate > Date(), app.appExtensions.isEmpty", handler)
        self.assertIn("minimuxer.core.isReady(withNetworkCheck: false)", handler)
        self.assertIn("AuthManager.shared.isAuthenticated, UserDefaults.standard.isDeviceRegistered", handler)

    def test_explicit_scoped_ui_and_build(self):
        adapter = (ROOT / "LiveContainerSwiftUI/Views/BloomBoxAdapters/BloomBoxAppleAccountAdapter.swift").read_text()
        view = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxAppleAccountView.swift").read_text()
        policy = (ROOT / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxIntegrationContracts.swift").read_text()
        workflow = (ROOT / ".github/workflows/build.yml").read_text()
        self.assertIn('case "cellular-local-phase": return ["cellular-ready", "cancel"]', policy)
        self.assertIn("BloomSignCellularPrototype", adapter)
        self.assertIn("guard available, #available(iOS 27, *)", adapter)
        self.assertIn("confirmCellular = true", view)
        self.assertIn('action: "app-refresh-cellular"', view)
        self.assertIn("done = refreshed.map { $0.isActive && $0.expiration > app.expiration }", view)
        self.assertIn("Desactiva modo avión.", view)
        auto = adapter.split("final class BloomBoxAutoRenewal", 1)[1]
        self.assertNotIn("app-refresh-cellular", auto)
        self.assertIn("if [ \"$GITHUB_REF\" = \"refs/heads/experiment/ios27-cellular-renewal\" ]; then", workflow)
        self.assertIn("BloomSignCellularPrototype bool true", workflow)
        self.assertNotIn("      - experiment/ios27-cellular-renewal", workflow)  # no push CI

if __name__ == "__main__":
    unittest.main()

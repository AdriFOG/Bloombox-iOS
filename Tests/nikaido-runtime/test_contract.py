"""Regression contract: dismissing Studio must never own the controller lifetime."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]

class RuntimeWiring(unittest.TestCase):
    def source(self, path):
        return (ROOT / path).read_text()

    def test_studio_uses_shared_runtime(self):
        s = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxNikaidoController.swift")
        self.assertIn("@StateObject private var host = NikaidoGameControllerHost.shared", s)
        self.assertIn(".onDisappear { host.endPreview() }", s)
        self.assertNotIn(".onDisappear { host.deactivate() }", s)
        self.assertIn("if previewOpen { previewLightColor", s)
        self.assertIn("controller?.light != nil || previewOpen", s)

    def test_guest_lifetime_has_unique_session_and_cleanup(self):
        s = self.source("MultitaskSupport/AppSceneViewController.m")
        self.assertIn("self.nikaidoSession = NSUUID.UUID.UUIDString", s)
        self.assertIn("startGuestWithSession:self.nikaidoSession", s)
        self.assertIn("endGuestWithSession:self.nikaidoSession", s)
        dock = self.source("MultitaskSupport/MultitaskDockView.swift")
        self.assertIn(".appSceneVC.bloomBoxFocusNikaidoProfile()", dock)

    def test_host_reasserts_effects_after_guest_start(self):
        s = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxNikaidoController.swift")
        self.assertIn("private func restartGuestKeepAlive()", s)
        self.assertIn("withTimeInterval: 2.0", s)
        self.assertIn("private func reassertGuestEffects()", s)
        self.assertIn("if !profile.lightStyle.animated { updateLight() }", s)
        self.assertIn("stopGuestKeepAlive()", s)
        self.assertIn("UIApplication.shared.applicationState != .background", s)

    def test_android_profile_is_not_the_husk_bundle_id(self):
        home = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxHomeScreen.swift")
        gamebox = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxGameBoxV2Screen.swift")
        self.assertIn('id.hasPrefix("husk/") ? $0.id', gamebox)
        for call in ("prepareAndroid", "androidDelivered", "cancelAndroid"):
            self.assertIn("BloomBoxNikaidoRuntime." + call + "(container: game.containerFolder, gameKey: game.key)", home)

if __name__ == "__main__":
    unittest.main()

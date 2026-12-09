"""Small, dependency-free contract tests: keep Nikaido demo isolated from BloomBox."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
REPO = ROOT.parents[1]

class NikaidoDemoContract(unittest.TestCase):
    def source(self, path):
        return (ROOT / path).read_text()

    def test_standalone_package_and_demo_app(self):
        pkg = self.source("Package.swift")
        demo = self.source("App/NikaidoStudioDemoApp.swift")
        project = self.source("project.yml")
        self.assertIn('name: "NikaidoKit"', pkg)
        self.assertIn("NikaidoStudioView(bridge: provider.bridge)", demo)
        self.assertIn("NikaidoKit:", project)
        self.assertIn("path: .", project)
        self.assertIn("CODE_SIGNING_ALLOWED: NO", project)

    def test_profile_ids_reuse_bloombox_raw_values(self):
        source = self.source("Sources/NikaidoKit/NikaidoProfile.swift")
        original = (REPO / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxNikaidoController.swift").read_text()
        for effect in ("fixed", "breathe", "rainbow", "pulse", "heartbeat",
                       "wave", "comet", "aurora", "fire", "police", "sparkle", "sunset"):
            self.assertIn(effect, source)
            self.assertIn(effect, original)
        for effect in ("off", "resistance", "weapon", "vibration", "soft",
                       "heavy", "sniper", "bow", "recoil", "rapid", "ramp"):
            self.assertIn(effect, source)
            self.assertIn(effect, original)
        for key in ("lightStyle", "lightBrightness", "lightSpeed", "leftTriggerStyle", "rightTriggerStyle"):
            self.assertIn(key, source)
            self.assertIn(key, original)
        self.assertIn('NikaidoStudio3D:demoProfile:v1', source)
        self.assertNotIn('BloomBoxNikaido:', source)

    def test_genuine_3d_view_and_camera_states(self):
        s = self.source("Sources/NikaidoKit/NikaidoScene.swift")
        self.assertIn("import SceneKit", s)
        self.assertIn("SCNShape", s)
        self.assertIn("SCNScene()", s)
        self.assertIn("SCNView", s)
        self.assertIn("SCNTransaction.animationDuration = reducedMotion ? 0 : 0.65", s)
        self.assertIn("case .lights:", s)
        self.assertIn("case .triggers:", s)
        self.assertIn("model.eulerAngles = SCNVector3(0.82", s)
        self.assertIn('name: "lights"', s)
        self.assertIn('name: "triggers"', s)
        self.assertIn("30", s)
        self.assertNotIn("setModeWeapon", s)
        self.assertNotIn("GCController", s)

    def test_ps1_resolution_and_pixel_filter_are_always_on(self):
        source = self.source("Sources/NikaidoKit/NikaidoScene.swift")
        self.assertIn("view.antialiasingMode = .none", source)
        self.assertNotIn("view.antialiasingMode = .multisampling2X", source)
        self.assertIn("view.contentScaleFactor = 1.0", source)
        self.assertIn("view.layer.contentsScale = 1.0", source)
        self.assertIn("view.layer.magnificationFilter = .nearest", source)
        self.assertIn("property.magnificationFilter = .nearest", source)
        self.assertIn("property.minificationFilter = .nearest", source)
        self.assertIn("property.mipFilter = .none", source)
        self.assertNotIn("retroModeEnabled", source)

    def test_real_hardware_driver_wired_to_ui_without_touching_host(self):
        s = self.source("App/NikaidoControllerDriver.swift")
        ui = self.source("Sources/NikaidoKit/NikaidoStudioView.swift")
        self.assertIn("import GameController", s)
        self.assertIn("GCController.controllers()", s)
        self.assertIn("GCDualSenseAdaptiveTrigger", s)
        self.assertIn("setModeWeaponWithStartPosition", s)
        self.assertIn("setModeVibrationWithStartPosition", s)
        self.assertIn("GCControllerDidConnect", s)
        self.assertIn("GCControllerDidDisconnect", s)
        self.assertIn("didEnterBackgroundNotification", s)
        self.assertIn("active = true", s)
        self.assertIn("guard active, foreground", s)
        # Only the adapter knows the physical device. The UI is engine-neutral.
        self.assertNotIn("NikaidoControllerDriver()", ui)
        self.assertNotIn("driver.", ui)
        self.assertIn("bridge.start()", ui)
        self.assertIn("bridge.toggleActive()", ui)
        self.assertIn("bridge.apply(value)", ui)
        self.assertIn("bridge.saveProfiles(savedProfiles)", ui)
        self.assertIn("guestEffectSnapshot()", self.source("Sources/NikaidoKit/NikaidoProfile.swift"))

    def test_nikaido_engine_bridge_supports_external_bloombox_engine(self):
        s = self.source("Sources/NikaidoKit/NikaidoStudioBridge.swift")
        ui = self.source("Sources/NikaidoKit/NikaidoStudioView.swift")
        self.assertIn("public init(bridge: NikaidoStudioBridge)", ui)
        self.assertNotIn("public init()", ui)
        self.assertIn("NikaidoDemoProvider", self.source("App/NikaidoDemoProvider.swift"))
        self.assertIn("hasActivationButton: true", self.source("App/NikaidoDemoProvider.swift"))
        self.assertIn("onApply: @escaping (NikaidoStudioProfile) -> Void", s)
        self.assertIn("onStart: @escaping () -> Void", s)
        self.assertIn("onStop: @escaping () -> Void", s)
        self.assertIn("loadProfiles: @escaping () -> [NikaidoSavedProfile]", s)
        self.assertIn("updateDeviceState", s)
        self.assertIn("bridge.hasActivationButton", ui)
        self.assertNotIn("NikaidoControllerDriver", self.source("Sources/NikaidoKit/NikaidoStudioBridge.swift"))
        for source in ["NikaidoStudioView.swift", "NikaidoStudioBridge.swift", "NikaidoScene.swift"]:
            self.assertNotIn("import GameController", self.source("Sources/NikaidoKit/" + source))
        self.assertIn("if bridge.usesDemoStorage { value.save() }", ui)

    def test_psp_layout_adapts_to_portrait_and_landscape(self):
        s = self.source("Sources/NikaidoKit/NikaidoStudioView.swift")
        theme = self.source("Sources/NikaidoKit/NikaidoStudioTheme.swift")
        self.assertIn("struct PSPWaves", theme)
        self.assertIn("NikaidoGlass", theme)
        self.assertIn("NikaidoColorSwatches", theme)
        self.assertIn("let landscape = geometry.size.width >= 690", s)
        self.assertIn("landscapeLayout", s)
        self.assertIn("portraitLayout", s)
        self.assertIn("navigationRail", s)
        self.assertIn("compactNavigation", s)
        self.assertIn("controllerStage", s)
        self.assertIn("lightingOptions", s)
        self.assertIn("triggerEffectsStrip", s)
        self.assertIn("triggerControlBar", s)
        self.assertIn("applyToBoth", s)
        self.assertIn("if editingLeft || applyToBoth", s)
        self.assertIn("NikaidoSavedProfile(name: title", s)
        self.assertIn("bridge.saveProfiles(savedProfiles)", s)
        self.assertIn("accessibilityReduceMotion", s)
        self.assertIn("renderer.focus", s)
        self.assertIn("value.save()", s)

    def test_ui_does_not_claim_unsupported_vibration(self):
        s = self.source("Sources/NikaidoKit/NikaidoStudioView.swift")
        self.assertIn("No activaremos efectos de vibración", s)
        self.assertIn("bridge.device.connected", s)
        self.assertIn("bridge.hasActivationButton", s)
        self.assertIn("NikaidoStudioView(bridge: provider.bridge)",
                      self.source("App/NikaidoStudioDemoApp.swift"))

if __name__ == "__main__":
    unittest.main()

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
        self.assertIn("Timer(timeInterval: 0.6, repeats: true)", s)
        self.assertIn("RunLoop.main.add(timer, forMode: .common)", s)
        self.assertIn("private func reassertGuestEffects()", s)
        self.assertIn("if !profile.lightStyle.animated || lightTimer == nil { updateLight() }", s)
        self.assertIn("stopGuestKeepAlive()", s)
        self.assertIn("UIApplication.shared.applicationState != .background", s)

    def test_unconfigured_guest_inherits_last_selected_effects(self):
        s = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxNikaidoController.swift")
        guest = s.split("private func selectGuest(_ guest: Guest)", 1)[1].split("func guestStarted", 1)[0]
        self.assertIn("refresh()", guest)
        self.assertIn("restartGuestKeepAlive()", guest)
        self.assertNotIn("releaseController()", guest)
        self.assertNotIn('gameKey = ""', guest)
        ended = s.split("func guestEnded(session: String)", 1)[1].split("private func restartGuestKeepAlive()", 1)[0]
        self.assertNotIn("releaseController()", ended)
        self.assertNotIn('gameKey = ""', ended)
        self.assertIn("restartGuestKeepAlive()", ended)

    def test_touch_tracking_and_scene_focus_do_not_reset_hardware(self):
        s = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxNikaidoController.swift")
        self.assertIn("RunLoop.main.add(timer, forMode: .common)", s)
        self.assertNotIn("withTimeInterval: 2.0", s)
        lifecycle = s.split("private init()", 1)[1].split("private func select(", 1)[0]
        background = lifecycle.split("UIApplication.didEnterBackgroundNotification", 1)[1]
        self.assertIn("return", background)
        self.assertNotIn("self.releaseController()", background.split("if note.name == .GCControllerDidDisconnect",1)[0])
        select = s.split("private func select(_ key: String)", 1)[1].split("func beginPreview", 1)[0]
        self.assertNotIn("stopEffects()", select)
        refresh = s.split("func refresh()", 1)[1].split("func sampleInput()", 1)[0]
        self.assertIn("controller = preferred", refresh)
        self.assertNotIn("releaseController()", refresh)



    def test_liveprocess_owns_guest_side_effects(self):
        host = self.source("MultitaskSupport/AppSceneViewController.m")
        extension = self.source("LiveProcess/main.m")
        agent = self.source("LiveProcess/BloomBoxNikaidoGuest.m")
        studio = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxNikaidoController.swift")
        self.assertIn("guestSnapshotForKey:self.nikaidoProfileKey", host)
        self.assertIn('userInfo[@"bloomBoxNikaidoGuestV1"] = guestEffects;', host)
        self.assertIn('appInfo[@"bloomBoxNikaidoGuestV1"]', extension)
        self.assertIn("BloomBoxNikaidoGuestStart((NSDictionary *)nikaidoGuestProfile);", extension)
        self.assertIn("dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER", agent)
        self.assertIn("GCDualSenseGamepad", agent)
        self.assertIn("setModeFeedbackWithStartPosition:", agent)
        self.assertIn("setModeWeaponWithStartPosition:", agent)
        self.assertIn("controller.unavailable", agent)
        self.assertIn("heartbeat.dualsense", agent)
        self.assertIn("Copiar diagnóstico Nikaido", studio)
        self.assertNotIn("setModeOff", agent)


    def test_guest_light_animation_is_independent_of_busy_game_main_queue(self):
        s = self.source("LiveProcess/BloomBoxNikaidoGuest.m")
        self.assertIn('dispatch_queue_create("com.bloombox.nikaido.guest-leds", DISPATCH_QUEUE_SERIAL)', s)
        self.assertIn('NikaidoGuestLightTimer', s)
        self.assertIn('120 * NSEC_PER_MSEC', s)
        self.assertIn('light.animation.started', s)
        self.assertIn('light.animation.heartbeat', s)
        self.assertIn('profile.lightStyle.', s)
        self.assertIn('NikaidoGuestWriteLight(preferred)', s)
        self.assertIn('if ([style isEqualToString:@"fixed"] && NikaidoGuestTicks % 3 == 0)', s)

    def test_host_does_not_override_animated_guest_leds(self):
        s = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxNikaidoController.swift")
        self.assertIn("activeSession == nil || previewOpen else { return }", s)
        self.assertIn("lightTimer?.invalidate()", s)
        self.assertIn("func endPreview()", s)
        self.assertIn("private func applyEffects()", s)

    def test_android_profile_is_not_the_husk_bundle_id(self):
        home = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxHomeScreen.swift")
        gamebox = self.source("LiveContainerSwiftUI/Views/BloomBox/BloomBoxGameBoxV2Screen.swift")
        self.assertIn('id.hasPrefix("husk/") ? $0.id', gamebox)
        for call in ("prepareAndroid", "androidDelivered", "cancelAndroid"):
            self.assertIn("BloomBoxNikaidoRuntime." + call + "(container: game.containerFolder, gameKey: game.key)", home)

if __name__ == "__main__":
    unittest.main()

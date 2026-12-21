"""Source-level checks. Validate actual touch routing and rotation on an iPhone."""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
views = root / "LiveContainerSwiftUI/Views"
settings = (views / "Settings/BloomBoxClassicBar.swift").read_text()
modules = (views / "BloomBox/BloomBoxModulesAndJIT.swift").read_text()
guest = (root / "MultitaskSupport/DecoratedAppSceneViewController.m").read_text()

heading = settings.split("struct BloomClassicExperimentsHeading:", 1)[1].split("struct BloomBoxClassicBarSettings", 1)[0]
assert "private var showHitboxes = false" in heading
assert ".onLongPressGesture(minimumDuration: 1)" in heading and "if revealed || showHitboxes" in heading
assert 'if module == .experimental' in modules.split("BloomClassicExperimentsHeading()", 1)[0]
assert 'BloomBox.ClassicHandleHitboxesChanged' in settings and 'BloomBox.ClassicHandleHitboxesChanged' in guest

guide = guest.split("- (void)setClassicHitboxForControl:", 1)[1].split("- (void)refreshClassicHitboxes", 1)[0]
assert "initWithFrame:button.bounds" in guide and "autoresizingMask" in guide
assert "guide.userInteractionEnabled = NO" in guide and "guide.accessibilityElementsHidden = YES" in guide
assert "if (!visible)" in guide and "[guide removeFromSuperview]" in guide
assert "min" not in guide.split("guide.layer.borderColor", 1)[1]
assert "acceptsTouch ? UIColor.systemGreenColor : UIColor.systemOrangeColor" in guide
opening = guest.split("- (void)showImmersiveMenu", 1)[1].split("- (void)scheduleImmersiveMenuDismissal", 1)[0]
assert opening.index("button.userInteractionEnabled = NO") < opening.index("[self refreshClassicHitboxes]")
assert opening.index("button.userInteractionEnabled = YES") < opening.index("visible:[BloomClassicBar hitboxesEnabled]")
assert "drag.allowableMovement = 16" in guest and "gesture.minimumPressDuration = values.duration" in settings
assert "pointInside:" not in guide and "addGestureRecognizer:" not in guide
print("PASS: optional, noninteractive guides use real control bounds and readiness")

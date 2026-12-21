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
assert "button.userInteractionEnabled = NO" not in opening and "button.transform" not in opening
assert "UIViewAnimationOptionAllowUserInteraction" in opening
assert "visual.transform" in opening and "visual.alpha" in opening
assert "view = view.superview" in guide
closing = guest.split("- (void)hideImmersiveMenu {", 1)[1].split("- (void)immersiveGoHome", 1)[0]
assert closing.index("backdrop.userInteractionEnabled = NO") < closing.index("[self refreshClassicHitboxes]")
assert "drag.allowableMovement = 16" in guest and "drag.cancelsTouchesInView = YES" in guest
assert "gesture.minimumPressDuration = values.duration" in settings
assert "pointInside:" not in guide and "addGestureRecognizer:" not in guide
drag = guest.split("- (void)dragImmersiveHandle:", 1)[1].split("- (void)viewDidLayoutSubviews", 1)[0]
began, moved = drag.split("} else if (gesture.state == UIGestureRecognizerStateChanged)", 1)
assert "self.immersiveHandleDragging = NO;" in began and "hideImmersiveMenuImmediately" not in began
assert moved.index("if (travel < moveThreshold) return;") < moved.index("self.immersiveHandleDragging = YES;")
assert "gesture.state == UIGestureRecognizerStateEnded && travel < moveThreshold" in moved
assert moved.count("[self toggleImmersiveMenu]") == 1
assert moved.index("if (gesture.state != UIGestureRecognizerStateEnded)") < moved.index('setInteger:closest forKey:')
assert "height - safe.bottom - 24" in guest
assert "minimum:safe.top + halfHeight" in moved and "safe.bottom - halfHeight" in moved
assert "convertRect:window.safeAreaLayoutGuide.layoutFrame fromView:window" in guest
assert "CGSizeEqualToSize(self.immersiveMenuSize" in guest and "UIEdgeInsetsEqualToEdgeInsets" in guest
print("PASS: fixed menu targets, stationary hold-release, drag intent, safe edges and overlay readiness")

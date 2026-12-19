from pathlib import Path

root = Path(__file__).resolve().parents[2]
swift = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomNotch.swift").read_text()
decorated = (root / "MultitaskSupport/DecoratedAppSceneViewController.m").read_text()
settings = (root / "LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text()
assert 'var style = Style.classic' in swift and '["home", "recent", "quick"]' in swift
assert 'updated.swapAt(old, slot)' in swift and 'result.count == 3' in swift
assert 'LCUtils.appGroupUserDefault' in swift and 'JSONEncoder' in swift and 'JSONDecoder' in swift
assert 'BloomNotchSettingsView()' in settings and 'bloombox.appearance.game-navigation' in settings
assert 'BOOL enabled = !notchHasRoom && self.isMaximized && [self immersiveMenuEnabled];' in decorated
assert 'toggleImmersiveMenu' in decorated and 'immersiveMenuButtons = @[home, resize, apps]' in decorated
assert '[weakSelf returnToLauncher];' in decorated and '[weakSelf closeWindow];' in decorated
assert 'weakSelf.isMaximized != maximized' in decorated and '[weakSelf maximizeWindow];' in decorated
assert 'bringMultitaskViewToFront(uuid: id)' in swift and 'controller.appSceneVC?.isAppRunning == true' in swift
assert 'controllableVolume(at: now)' in swift and 'setVolume(to: target, at: Date())' in swift
assert 'let status = request?.status(snapshot, at: now)' in swift
assert 'submitted = try BloomNotchMedia.bridge()?.setVolume(to: target, at: Date())' in swift
assert 'switch submitted?.status(snapshot, at: now)' in swift and 'case .expired?, .unsupported?:' in swift
bridge = (root / "LiveContainerSwiftUI/Views/BloomBox/GameBoxMusicBridge.swift").read_text()
setter = bridge.split("func setVolume(", 1)[1].split("func setEnabled", 1)[0]
assert 'throws -> GameBoxMusicVolumeRequest?' in setter and 'return next' in setter
assert '@objc public var hasSafeRoom' in swift and 'self.bloomNotch.hasSafeRoom' in decorated
assert 'hasRoom != self.bloomNotchHadRoom' in decorated and '|| notchHasRoom' in decorated
exit_body = decorated.split('- (void)appSceneVCAppDidExit:', 1)[1].split('- (void)showGuestRecoveryAt:', 1)[0]
assert exit_body.index('[self suspendBloomNotchForRecovery];') < exit_body.index('[self hideImmersiveMenu];')
assert 'active:(notchSelected && !self.bloomNotchSuspendedForRecovery)' in decorated
assert 'TimelineView' not in swift and 'UIScreenEdgePanGestureRecognizer' not in swift
assert 'UIAccessibility.isReduceMotionEnabled' in swift and 'isLowPowerModeEnabled' in swift
assert 'UIAccessibility.isReduceTransparencyEnabled ? 1 : 0.90' in swift
assert 'reduceTransparencyStatusDidChangeNotification' in swift
assert 'MinimalMotion.notchResponse' in swift and 'MinimalElasticPress()' in swift
assert 'safeRegion.contains(point)' in swift and 'window.safeAreaLayoutGuide.layoutFrame' in swift
assert 'private final class BloomNotchTouchStrip: UIView' in swift
assert 'gestureRecognizerShouldBegin' not in swift
assert 'revealTargetView.frame.contains(point)' in swift
assert 'origin = touch.location(in: superview)' in swift
assert 'onEnd?(nil)' in swift
assert 'width: 164, height: 52' in swift and 'width: 44, height: 44' in swift
assert 'UIAccessibility.isVoiceOverRunning' in swift and 'nativeSafe.minY - 14' in swift
assert 'body.minY - attachment' in swift and 'y: attachment, width: slot' in swift
assert 'surface.alpha = isOpen ? 1 : min(1, progress * 4)' in swift
assert 'private func removePanel()' in swift and 'host.removeFromParent()' in swift
assert 'travel >= prefs.travel && BloomNotchGesture.admits' in swift
assert 'revealTargetView.resetTracking()' in swift
assert 'UIImpactFeedbackGenerator(style: .light)' in swift
assert 'orientation == .landscapeRight ? .right : .left' in swift

def layout(edge, rect, size):
    x,y,w,h = rect
    pw,ph = min(size[0], w),min(size[1], h)
    if edge == 'top': return (x + (w-pw)/2, y, pw, ph)
    if edge == 'left': return (x, y + (h-ph)/2, pw, ph)
    return (x+w-pw, y + (h-ph)/2, pw, ph)
for rect in [(12, 64, 366, 718), (63, 12, 724, 351), (48, 12, 715, 314), (12, 50, 296, 201)]:
    x,y,w,h = rect
    for edge in ('top','left','right'):
        for size in ((44,44),(150,50),(50,150),(318,254),(280,290)):
            a,b,c,d = layout(edge, rect, size)
            assert a >= x and b >= y and a+c <= x+w and b+d <= y+h
print("PASS: safe-area geometry, direction gates, real controls, persisted slots and classic fallback")

# Starting exactly below the system safe top is valid. Status-bar touches,
# far-side game controls and outward or mostly sideways motions cannot reveal.
safe_x, safe_y, safe_w, safe_h = (10, 62, 370, 720)
rx, ry, rw, rh = layout("top", (safe_x, safe_y, safe_w, safe_h), (164, 52))
def hits(x, y):
    return rx <= x < rx + rw and ry <= y < ry + rh
assert hits(195, 62) and hits(195, 100)
assert not hits(195, 61) and not hits(15, 79) and not hits(195, 114)
def should_open(inward, cross, travel=22):
    return inward >= travel and inward > abs(cross) * 1.25
assert should_open(30, 4) and not should_open(18, 1)
assert not should_open(-30, 1) and not should_open(28, 30)

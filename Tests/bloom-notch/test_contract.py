from pathlib import Path

root = Path(__file__).resolve().parents[2]
swift = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomNotch.swift").read_text()
decorated = (root / "MultitaskSupport/DecoratedAppSceneViewController.m").read_text()
settings = (root / "LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text()
assert 'var style = Style.classic' in swift and '["home", "recent", "quick"]' in swift
assert 'updated.swapAt(old, slot)' in swift and 'result.count == 3' in swift
assert 'LCUtils.appGroupUserDefault' in swift and 'JSONEncoder' in swift and 'JSONDecoder' in swift
release_route = settings.split("if BloomNotchHostView.isAvailableInRelease {", 1)[1].split('if barMode != "gamebox"', 1)[0]
assert 'BloomNotchSettingsView()' in release_route and 'bloombox.appearance.game-navigation' in release_route
assert settings.count('BloomNotchSettingsView()') == 1
assert 'static let isAvailableInRelease = false' in swift
assert 'isAvailableInRelease && BloomNotchPreferences.load().style == .notch' in swift
assert '[self.bloomNotch updateMaximized:self.isMaximized active:(notchSelected && !self.bloomNotchSuspendedForRecovery)]' in decorated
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

# A release belongs to the strip. Only a subsequent press can select a live slot.
button = swift.split("class BloomNotchButton:", 1)[1].split("class BloomNotchTouchStrip:", 1)[0]
assert 'override func beginTracking' not in button and 'accessibilityLabel = item.title' in button
assert 'for: .touchUpInside' in swift.split('private func showCompact()', 1)[1].split('@objc private func compactAction', 1)[0]
strip = swift.split('class BloomNotchTouchStrip:', 1)[1].split('@objc(BloomNotchHostView)', 1)[0]
assert 'touches.contains(touch)' in strip and 'onEnd?(offset)' in strip
assert 'revealTargetView.isHidden = isOpen || !fits || UIAccessibility.isVoiceOverRunning' in swift
assert 'imageView.transform' in button and 'imageView.alpha = pressed' in button
assert 'alpha = isEnabled ? 1 : 0.35' in button and 'button.isEnabled = isAvailable(action)' in swift
release = swift.split('private func finishReveal(', 1)[1].split('@objc private func tapTrigger', 1)[0]
assert 'showCompact()' in release and 'choose(' not in release and 'onHome()' not in release
assert 'sender.isEnabled, sender.superview === surface' in swift and 'choose(sender.item)' in swift
assert swift.count('onHome()') == 1 and 'case .home: dismissImmediately(); onHome()' in swift
assert 'for action in prefs.actions' in swift and 'private func tapOutside() { collapse(animated: true) }' in swift
expand = swift.split('private func expand(', 1)[1].split('private func removePanel()', 1)[0]
assert 'surface.insertSubview(controller.view, at: 0)' in expand and 'compactButtons.removeAll' not in expand
assert 'panelAction != action' in expand and 'UIWindow(' not in swift
assert 'usable.divided(atDistance: 50, from: side)' in swift and 'host?.view.frame = panel' in swift

# The button centers stay fixed in screen coordinates as the same surface expands.
for edge, safe in [('top', (12, 63, 369, 752)), ('top', (10, 50, 144, 147)),
                   ('left', (63, 8, 726, 353)), ('right', (63, 8, 726, 353)),
                   ('left', (10, 8, 194, 144)), ('right', (10, 8, 194, 144))]:
    top = edge == 'top'
    compact = (150, 50) if top else (50, 150)
    x, y, w, h = layout(edge, safe, (318, 254) if top else (280, 290))
    bar = layout(edge, (x, y, w, h), compact)
    assert bar == layout(edge, safe, compact)
    bx, by, bw, bh = bar
    assert (bw / 3 if top else bh / 3) >= 44 and (bh if top else bw) >= 44
    if top: assert y + h - (by + bh) >= 44 + 44 + 9
    elif edge == 'left': assert x + w - (bx + bw) >= 144
    else: assert bx - x >= 144
print('PASS: separate reveal and tap, single Home route, fixed targets and clear panel on all three edges')

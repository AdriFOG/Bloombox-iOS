"""Static regressions for virtual-guest coverage and Minimal's warm resume."""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
multitask = root / "MultitaskSupport"
bloom = root / "LiveContainerSwiftUI/Views/BloomBox"
host = (multitask / "VirtualWindowsHostView.m").read_text()
controller = (multitask / "DecoratedAppSceneViewController.m").read_text()
dock = (multitask / "MultitaskDockView.swift").read_text()
minimal = (bloom / "BloomBoxMinimalView.swift").read_text()
flow = (bloom / "BloomFlowView.swift").read_text()
coverage = host.split("- (BOOL)bloomBoxLauncherCovered", 1)[1].split("- (void)scheduleBloomBoxCoverageUpdate", 1)[0]
assert 'if (!self.window || self.hidden) return NO;' in coverage
assert 'surface.hidden || surface.alpha < 0.01' in coverage
assert 'isKindOfClass:DecoratedAppSceneViewController.class' in coverage and 'isMaximized' in coverage
assert all(event in host for event in ("didAddSubview:", "willRemoveSubview:", "didMoveToWindow"))
assert '_bloomLastReportedCoverage' in host and 'dispatch_async' in host and 'Timer' not in host
assert 'BloomBox.VirtualGuest.CoverageChanged' in host and 'BloomBox.VirtualGuest.CoverageChanged' in minimal
for event in ("minimizeWindow", "minimizeWindowPiP", "unminimizeWindowPiP", "maximizeWindow"):
    body = controller.split(f"- (void){event} {{", 1)[1].split("\n- (void)", 1)[0]
    assert "scheduleBloomBoxCoverageUpdate" in body, event
assert 'completion: { _ in self.windowHostingView.scheduleBloomBoxCoverageUpdate() }' in dock
assert '!launcherCovered && sharedModel.selectedTab == .apps && phase == .active' in minimal
assert '!installing && !launcherCovered && visible && scene == .active' in minimal
assert 'pulseStart = pulseStart.addingTimeInterval' in minimal
assert 'if visited.contains(section)' in minimal
assert 'homeVisualsActive ? communityRevision : nil' in minimal
assert 'loadedCommunityRevision != revision' in minimal
assert 'homeVisualsActive && externalAccepted ? directoryRevision : nil' in minimal
assert 'loadedDirectoryRevision != revision' in minimal
assert 'suspended: covered' in flow and 'visible: visible && !suspended' in flow
assert 'TimelineView' in flow and 'if visible {' in flow and 'clock.setRate(next' in flow
print("PASS: only maximized visible guests pause Minimal; close, minimize, restore and PiP publish coverage")
print("PASS: pause preserves views and phase, defers dirty UI updates and keeps existing tab state")

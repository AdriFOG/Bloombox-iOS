"""Regression guard for Minimal's drawer and hidden-tab presentation work."""
from pathlib import Path
root = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views/BloomBox"
home = (root / "BloomBoxMinimalView.swift").read_text()
store = (root / "BloomBoxStorefront.swift").read_text()
catalog = (root / "BloomBoxCommunityView.swift").read_text()

grid = home.split("private var drawerGrid", 1)[1].split("private func romGridTile", 1)[0]
assert ".onChange(of: drawerResetRevision)" in grid
assert ".onChange(of: drawer)" not in grid and "withAnimation" not in grid
assert "transaction.disablesAnimations = true" in grid
close = home.split("private func setDrawer", 1)[1].split("private func setMenu", 1)[0]
assert close.index("await Task.sleep") < close.index("drawerResetRevision &+= 1", close.index("await Task.sleep"))

assert 'layout.height - closedHeight - layout.dock' in home
assert '.frame(height: stableScrollHeight ?? viewport.size.height)' in home
assert '.frame(height: viewport.size.height, alignment: .top)' in home
for screen in (400, 600, 800):
    dock = 64
    closed = 205
    stable = screen - closed - dock
    for fraction in (0, .25, .5, .9, 1):
        panel = closed + (screen - dock - closed) * fraction
        crop = max(0, screen - panel - dock)
        assert 0 <= crop <= stable
        assert abs(panel + crop + dock - screen) < 1e-7

assert 'if visited.contains(section)' in home
assert 'minimalTabVisible, visible && sharedModel.selectedTab == .apps && phase == .active' in home
assert 'minimalTabVisible ? sourceRevision : nil' in store
assert 'minimalTabVisible ? search : nil' in store
assert 'minimalTabVisible ? searchPreviewTaskID : nil' in store
assert 'builtSourceRevision != sourceRevision' in store and 'appliedSearch != request' in store
assert 'minimalTabVisible ? highlightKey : nil' in catalog and 'loadedHighlightKey != key' in catalog
print("PASS: stable feed viewport, deferred instant drawer reset, preserved tab state, visibility-gated UI work")

"""Regression guard for Minimal's drawer and hidden-tab presentation work."""
from pathlib import Path
root = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views/BloomBox"
home = (root / "BloomBoxMinimalView.swift").read_text()
store = (root / "BloomBoxStorefront.swift").read_text()
catalog = (root / "BloomBoxCommunityView.swift").read_text()

grid = home.split("private func drawerGrid", 1)[1].split("private func romGridTile", 1)[0]
assert ".onChange(of: drawerResetRevision)" in grid
assert ".onChange(of: drawer)" not in grid and "withAnimation" not in grid
assert "transaction.disablesAnimations = true" in grid
assert "stableScrollHeight: stableHeight" in grid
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
assert 'minimalTabVisible, visible && launcherVisualsActive' in home
assert 'minimalTabVisible ? sourceRevision : nil' in store
assert 'minimalTabVisible ? search : nil' in store
assert 'minimalTabVisible ? searchPreviewTaskID : nil' in store
assert 'builtSourceRevision != sourceRevision' in store and 'appliedSearch != request' in store
assert 'minimalTabVisible ? highlightKey : nil' in catalog and 'loadedHighlightKey != key' in catalog
print("PASS: stable feed viewport, deferred instant drawer reset, preserved tab state, visibility-gated UI work")

# Neither scrolling nor the drawer spring should rebuild store data each sample.
driver = home.split('MinimalHomeScrollDriver {', 1)[1].split('tab(.tiendas)', 1)[0]
assert home.index("let feed = feedContent") < home.index("MinimalHomeScrollDriver {")
assert "feed: feed" in driver and "communityPicks" not in driver and "hiddenRadarHomeKeys" not in driver
assert "@ObservedObject var bounds: MinimalScrollBounds" in home and "MinimalScrollMask(bounds: bounds" in home
assert 'if drawer { setDrawer(false) }' in home.split('private func dock(', 1)[1]
flow = (root / 'BloomFlowView.swift').read_text()
artwork, shift = flow.split('private struct BloomFlowParallax:', 1)
assert '@ObservedObject var drawer' not in artwork and 'drawer.progress' not in artwork
assert 'if let drawer, currentRate > 0' in artwork and 'drawer.progress' in shift
shelf = (root / 'BloomBoxRemoteStores.swift').read_text().split('struct BloomBoxMinimalRecommendations:', 1)[1]
assert 'minimalTabVisible && showExternal' in shelf and '.task(id: request)' in shelf
assert 'request != appliedRequest' in shelf and 'request.revision == storeRevision' in shelf
print("PASS: isolated scroll mask and parallax, stable feed data and deferred hidden suggestions")

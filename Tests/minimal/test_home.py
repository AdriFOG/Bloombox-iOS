"""Source entry points and geometry invariants. Device gestures still need UIKit."""
from pathlib import Path

views = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views"
ui = views / "BloomBox"
root = (ui / "BloomBoxLauncherRoot.swift").read_text()
launcher = (views / "AppList/LCAppListView.swift").read_text()
home = (ui / "BloomBoxMinimalView.swift").read_text()
store = (ui / "BloomBoxRemoteStores.swift").read_text()
news = (ui / "BloomBoxNewsPage.swift").read_text()
assert 'LCAppListView(openInterface: { showModeSheet = true })' in root
assert 'currentLauncherPreference == "minimal"' in launcher
assert 'BloomBoxMinimalView(apps: launcherApps,' in launcher
assert 'openTool: openGameBoxTool' in launcher
header = home.split('private func headerPanel')[1].split('private func topButton')[0]
assert header.count('topButton(') == 3
assert 'Text(BloomBoxProfileStore.active.name)' in header.split('if !small')[0]
for entry in ['action: openInterface', 'openTool("settings")', 'BloomBoxUpdater.shared.showPanel = true']:
    assert entry in header
assert '.frame(width: 44, height: 44)' in home and '.background(Color.white, in: Circle())' in home
assert 'coordinateSpace: .global' in home
feed = home.split('private func news(')[1].split('private func dock(')[0]
assert feed.index('.frame(height: viewport)') < feed.index('.clipped()') < feed.index('.padding(.top, top)')
assert 'let top = panelHeight + 22' in feed and 'layout.height - top - layout.dock - 15' in feed
assert '.padding(.bottom, 24)' in feed
for height in (548, 647, 759, 818, 932):
    closed = min(250, max(204, height - 66 - 120))
    expanded = height - 66 - 37
    for panel in range(166, expanded + 1):
        top = panel + 22
        viewport = max(0, height - top - 66 - 15)
        assert top + viewport == height - 81
        if panel <= closed:
            assert viewport > 0
assert 'BloomBoxGameBoxNewsView()' in feed and 'BloomBoxRemoteNewsSection()' in news
assert 'BloomBoxMinimalRecommendations(apps: apps)' in feed
shelf = store.split('struct BloomBoxMinimalRecommendations')[1]
assert 'catalog.$listings' in shelf and 'ports.$iosPorts' in shelf
assert 'retained + Array(remaining.shuffled()' in shelf
assert 'focusedListingID: app.id' in shelf and 'listingCard(listing)' in store
assert 'BloomBoxIOSPortDetails(port: port)' in shelf and 'port.coverURL' in shelf
assert 'InstallAppNotification' not in shelf
print("PASS: Minimal launcher, profile, actions, feed bounds, news and store routes")

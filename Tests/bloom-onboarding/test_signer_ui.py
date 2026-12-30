"""Check the user entry points, including the unavailable and legacy routes."""
from pathlib import Path
views = Path(__file__).resolve().parents[2] / "LiveContainerSwiftUI/Views"
apps = (views / "AppList/LCAppListView.swift").read_text()
home = (views / "BloomBox/BloomBoxHomeScreen.swift").read_text()
assert "LiveBoardHomeScreen(apps: launcherApps" in apps
assert "if appListUsesBari { return LiveContainerHomeAdapter.eligibleGuests(sharedModel.apps) }" in apps
assert "if usesBari { return LiveContainerHomeAdapter.eligibleGuests(sharedModel.apps) }" in home
assert "appListUsesBari ? LiveContainerHomeAdapter.eligibleGuests(sortedApps)" in apps
assert "return sharedModel.apps + (builtInSideStore.map { [$0] } ?? [])" in apps
assert "return sharedModel.apps + apps.filter { LiveContainerHomeAdapter.isEmbeddedSigner($0) }" in home
assert "@AppStorage(BBSigner.key) private var appListSigner" in apps
assert "@AppStorage(BBSigner.key) private var signingProvider" in home
print("PASS reversible signer visibility in list and home")

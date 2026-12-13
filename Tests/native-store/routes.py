"""Route contracts only. Device rendering and touch are outside this check."""
from pathlib import Path
root = Path(__file__).resolve().parents[2]
views = root / "LiveContainerSwiftUI/Views"
b = views / "BloomBox"
launcher = (views / "AppList/LCAppListView.swift").read_text()
home = (b / "BloomBoxMinimalView.swift").read_text()
store = (b / "BloomBoxStorefront.swift").read_text()
native = (b / "BloomBoxRemoteStores.swift").read_text()
index = (b / "BloomBoxStoreIndex.swift").read_text()
transport = (b / "BloomBoxStoreTransport.swift").read_text()
assert 'LiveBoardHomeScreen(apps: launcherApps' in launcher
assert 'BloomBoxMinimalView(apps: apps' in (b / 'BloomBoxHomeScreen.swift').read_text()
assert 'tab(.tiendas)' in home and 'tab(.inicio)' in home and 'activeTab = section' in home
assert 'BloomBoxAppStore(apps: apps, embedded: true' in home and 'dock(layout: layout)' in home
assert 'BloomBoxAppStore(apps: launcherApps' in launcher
assert 'BloomBoxAppStore(apps: currentGuests' in (b / 'BloomBoxHomeScreen.swift').read_text()
for phrase in ['BBStoreFront(apps:', 'BBStoreRepository.shared.refresh()', 'BloomBoxAppCatalog.shared',
               '.sheet(item: $selection)', 'BBExternalDetails(item: item)', 'BloomBoxCuratedCollection(apps:',
               'LazyVGrid', 'results.prefix(limit)', 'limit += 48', 'BBStoreFavorites.toggle',
               'confirmationDialog', 'openURL(target)', 'if next.state == .disabled']:
    assert phrase in store, phrase
for phrase in ['decoded.apps.count <= 120', 'data.count < 300_000', 'decoded.schemaVersion == 1',
               'sourceVerified == true', 'selected.verifiedGuestIPA', 'selected.sha256',
               'NSNotification.InstallAppNotification', 'BloomBoxIOSPortsSection(search: query)']:
    assert phrase in native, phrase
for forbidden in ['InstallAppNotification', 'sourceVerified', 'LCAltStoreSourcesView', 'installFromUrl', 'WKWebView']:
    assert forbidden not in store + transport + index
assert 'listing.verifiedGuestIPA' in store and 'matchesApprovedPackage' in store
assert 'Instalar bajo mi responsabilidad' in store and 'item.installReason(englishUI)' in native
assert 'completionHandler(nil)' in transport and 'limit - data.count' in transport
assert 'catalog/ios-sources.json' in index and 'entry.requiresUserConfirmation == true' in index
print("PASS: Minimal + Home -> native storefront, separate details, confirmation and curated install contract.")

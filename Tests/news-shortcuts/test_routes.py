#!/usr/bin/env python3
"""Static contract for News quick-access links to native tweak screens.

Does not build the iOS app; the next authorized build validates SwiftUI.
"""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
news = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxNewsPage.swift").read_text()
home = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxHomeScreen.swift").read_text()
store = (root / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxRemoteStores.swift").read_text()
manager = (root / "LiveContainerSwiftUI/Views/BloomBoxMyTweaksView.swift").read_text()

# Existing persisted IDs and user-defined order/hidden switches must survive.
assert 'BloomBoxNewsQuickAccessOrderV1' in news
assert 'BloomBoxNewsQuickAccessHiddenV1' in news
assert 'for item in BloomBoxNewsShortcut.allCases where !result.contains(item)' in news
assert 'persistOrder(items)' in news
assert 'setVisible(item, $0)' in news

# Two distinct discoverable quick-access destinations, in both languages.
assert 'case apkStore, appStore, tweakStore, myTweaks, themes' in news
for text in (
    'case .tweakStore: return BloomBoxL10n.pick("Tienda de tweaks", "Tweak Store", useEnglish: english)',
    'case .myTweaks: return BloomBoxL10n.pick("Mis tweaks", "My tweaks", useEnglish: english)',
    'case .tweakStore: return "puzzlepiece.extension.fill"',
    'case .myTweaks: return "slider.horizontal.3"',
):
    assert text in news, text

# Reuse the native store and the exact installed-tweaks manager, not a duplicate.
assert 'case .tweakStore: storeFocusedApp = nil; tweakStorePresented = true' in home
assert 'case .myTweaks: myTweaksPresented = true' in home
assert '.sheet(isPresented: $tweakStorePresented' in home
assert 'BloomBoxTweakStore(apps: currentGuests, focusedApp: storeFocusedApp)' in home
assert '.sheet(isPresented: $myTweaksPresented)' in home
assert 'BloomBoxMyTweaksView()' in home
assert 'myTweaksPresented = false' in home
assert 'struct BloomBoxTweakStore: View' in store
assert 'struct BloomBoxMyTweaksView: View' in manager

print("News tweaks shortcuts: existing preferences retained; store and manager routes connected.")

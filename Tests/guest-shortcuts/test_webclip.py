#!/usr/bin/env python3
"""Source-level regression checks for the opt-in Web Clip alternative.

Requires real iOS testing of Files export, profile installation and launch.
"""
from pathlib import Path

root = Path(__file__).resolve().parents[2]
views = root / "LiveContainerSwiftUI/Views"
guide = (views / "BloomBox/BloomBoxGuestShortcut.swift").read_text()
modules = (views / "BloomBox/BloomBoxModulesAndJIT.swift").read_text()
adapter = (views / "BloomBoxAdapters/BloomBoxGuestShortcutAdapter.swift").read_text()
host = (views / "AppList/LCAppListView.swift").read_text()
minimal = (views / "BloomBox/BloomBoxMinimalView.swift").read_text()
home = (views / "BloomBox/BloomBoxHomeScreen.swift").read_text()

# Both views share a host-local opt-in, absent by default.
for source in (guide, modules):
    assert "@AppStorage(BBGuestShortcut.webClipExperimentKey, store: .standard)" in source
    assert "private var webClipExperimentEnabled = false" in source
assert 'if webClipExperimentEnabled {' in guide
assert 'guard webClipExperimentEnabled, let app = target.resolve(model.apps)' in guide
assert 'UserDefaults.standard.bool(forKey: BBGuestShortcut.webClipExperimentKey)' in guide

# Keep the original entry points and the original Shortcuts flow.
assert 'if let shortcut = app.shortcut' in minimal
assert 'if let shortcut, BBGuestShortcut.eligible(app)' in home
assert 'if BBGuestShortcut.eligible(app) { shortcutGuide = BBGuestShortcut.make(app) }' in host
assert 'BBShortcutGuide(target: target)' in host
assert 'shortcuts://create-shortcut' in guide
assert 'UIPasteboard.general.setItems' in guide
assert 'target.resolve(model.apps) != nil, let link = target.register()' in guide

# Export only one removable Web Clip. No MDM enrollment, certificates, VPN,
# permissions or arbitrary guest-launch paths in the new document.
clip = guide.split('private struct BBWebClipDocument: FileDocument', 1)[1].split('struct BBShortcutGuide: View', 1)[0]
assert 'let link = target.register()' in clip and 'BBGuestShortcut.target(link) != nil' in clip
assert '"URL": link.absoluteString' in clip
assert '"PayloadType": "com.apple.webClip.managed"' in clip
assert '"PayloadType": "Configuration"' in clip
assert '"PayloadContent": [payload]' in clip
assert '"IsRemovable": true' in clip and '"PayloadRemovalDisallowed": false' in clip
assert '"PayloadIdentifier": identifier + ".icon"' in clip
assert '"PayloadUUID": UUID().uuidString' in clip
assert 'bundle-name=' not in clip and 'container-folder-name=' not in clip
assert 'PropertyListSerialization.data(fromPropertyList: profile, format: .xml' in clip
assert '.fileExporter(isPresented: $exportingWebClip' in guide
assert 'defaultFilename: "BloomBox-Shortcut.mobileconfig"' in guide
assert 'profile == BloomBoxProfileStore.active.id' in adapter
assert '!app.uiIsHidden' in adapter
assert 'matches.count == 1' in adapter
assert 'if url.host == "bb-guest"' in host and 'target.resolve(sharedModel.apps)' in host
print("PASS: opt-in, shared launch menu, local removable profile, unchanged Shortcuts and profile checks.")

# Normal iOS 17+ entry presents Safari itself, not a second confirmation form.
assert 'if #available(iOS 17.0, *), !webClipExperimentEnabled {' in guide
assert 'if let safari {\n                safari.ignoresSafeArea()' in guide
assert '.task { @MainActor in start() }' in guide
assert 'else if failed {\n                fallbackGuide' in guide
assert 'didCompleteInitialLoad didLoadSuccessfully: Bool' in guide
assert 'if !didLoadSuccessfully { loadFailure() }' in guide
assert '.fullScreenCover(item: $shortcutGuide) { target in BBShortcutGuide(target: target) }' in host
assert 'stored.resolve(model.apps) === app' in guide
print('PASS: direct Safari presentation, load-failure fallback and current-profile validation.')

# Build 499 regressed physical-device cold launches. Retain the normal host
# preparation and queued URL dispatch until a new cold-start flow is validated.
tabs = (views / "LCTabView.swift").read_text()
scene = (root / "LiveContainerSwiftUI/App/AppDelegate.swift").read_text()
assert 'LiveBoardRootView()' in tabs and '.modifier(BloomBoxMainBar())' in tabs
assert '.onOpenURL { url in' in tabs and 'dispatchURL(url: url)' in tabs
assert 'sharedModel.deepLink = url' in tabs
assert 'if sharedModel.selectedTab == .apps, let link = sharedModel.deepLink' in host
assert 'directShortcut:' not in host and 'startupShortcutURL' not in scene
print("PASS: ordinary host startup and queued shortcut dispatch; premature cold launch removed.")

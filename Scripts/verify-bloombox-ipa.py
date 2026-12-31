#!/usr/bin/env python3
"""Validate the BloomBox+SideStore IPA, including the ActivityKit extension."""
import hashlib
import base64
import plistlib
import sys
import zipfile
from pathlib import Path

ipa = Path(sys.argv[1] if len(sys.argv) > 1 else "LiveContainer+SideStore.ipa")
if not ipa.is_file():
    raise SystemExit(f"Missing IPA: {ipa}")
with zipfile.ZipFile(ipa) as archive:
    entries = set(archive.namelist())
    app = "Payload/LiveContainer.app/"
    widget = app + "PlugIns/ManzanaExpiryWidget.appex/"
    for relative in (
        app + "Info.plist", widget + "Info.plist", widget + "ManzanaExpiryWidget",
        app + "PlugIns/LiveProcess.appex/LiveProcess",
        app + "PlugIns/JITHelper.appex/ShareExtension",
    ):
        if relative not in entries:
            raise SystemExit(f"Missing essential IPA component: {relative}")
    if not any("/SideStoreApp.framework/" in name for name in entries):
        raise SystemExit("Embedded SideStore app is missing")
    # Verify the bytes in the IPA itself, not just a successful CI lint of
    # a source file that Xcode may have excluded from the app.
    translation_path = app + "en.lproj/Localizable.strings"
    if translation_path not in entries:
        raise SystemExit("BloomBox IPA is missing the English language table")
    english_table = archive.read(translation_path)
    expected_table = Path("Resources/en.lproj/Localizable.strings").read_bytes()
    if english_table != expected_table or english_table.count(b" = ") < 700:
        raise SystemExit("BloomBox IPA does not contain the complete English translations")

    # Verify the exact owner-supplied starter theme bytes, not just filenames.
    for theme, sha256 in {
        "KirbyPink": "307754522eedd7d152d9a74e4eb4b881ec0f466c3cdf962834601942ebacfa78",
        "YellowBowser": "fa20237daf39266247eb9a5fc8d003da4bde87c235e0affef287d0f8d6e0a82a",
    }.items():
        bundled = app + "StarterThemes/" + theme + ".bbtheme"
        preview = app + "StarterThemes/" + theme + ".jpg"
        if theme == "YellowBowser":
            import json
            manifest = app + "StarterThemes/YellowBowser.json"
            hashes = json.loads(archive.read(manifest))
            if any(n.endswith("/YellowBowser.bbtheme") for n in entries):
                raise SystemExit("Optional theme unexpectedly bundled")
            if len(hashes) != 9 or any(len(h) != 64 for h in hashes):
                raise SystemExit("Incomplete optional theme manifest")
            if not archive.read(preview).startswith(bytes.fromhex("ffd8ff")):
                raise SystemExit("Missing offline preview")
            continue
        if bundled not in entries or preview not in entries:
            raise SystemExit("Missing packaged BloomBox starter theme or preview: " + theme)
        if hashlib.sha256(archive.read(bundled)).hexdigest() != sha256:
            raise SystemExit("BloomBox starter theme bytes changed: " + theme)
        if not archive.read(preview).startswith(bytes.fromhex("ffd8ff")):
            raise SystemExit("BloomBox starter theme preview is not JPEG: " + theme)

    gif_path = app + "BloomBoxSleepingKirby.gif"
    if gif_path not in entries:
        raise SystemExit("BloomBox IPA is missing the sleeping Kirby animation")
    expected_gif = base64.b64decode(Path("Resources/Branding/BloomBoxSleepingKirby.gif.b64").read_text().strip(), validate=True)
    if archive.read(gif_path) != expected_gif:
        raise SystemExit("BloomBox sleeping Kirby animation changed during packaging")

    host = plistlib.loads(archive.read(app + "Info.plist"))
    ext = plistlib.loads(archive.read(widget + "Info.plist"))
    # Check the packaged URL registrations, not just the source plist.
    url_types = host.get("CFBundleURLTypes", [])
    for scheme in ("livecontainer", "bloombox", "sidestore", "sidestore-com.kdt.livecontainer"):
        if not any(item.get("CFBundleURLSchemes") == [scheme] for item in url_types):
            raise SystemExit(f"Missing dedicated URL registration in packaged BloomBox: {scheme}")
    # Opening an IPA in Files must survive Xcode packaging and post-branding.
    file_types = {
        uti
        for declaration in host.get("CFBundleDocumentTypes", [])
        for uti in declaration.get("LSItemContentTypes", [])
    }
    imported = {
        item.get("UTTypeIdentifier"): item
        for item in host.get("UTImportedTypeDeclarations", [])
    }
    for uti, extension in (
        ("com.bloombox.ipa-archive", "ipa"),
        ("com.bloombox.tipa-archive", "tipa"),
    ):
        if uti not in file_types:
            raise SystemExit(f"Packaged BloomBox is not registered to open {extension} from Files")
        if extension not in imported.get(uti, {}).get("UTTypeTagSpecification", {}).get("public.filename-extension", []):
            raise SystemExit(f"Packaged BloomBox lost its {extension} imported type")
    if host.get("CFBundleName") != "BloomBox" or host.get("CFBundleDisplayName") != "BloomBox":
        raise SystemExit("Wrong app! Latest BloomBox display name missing from final IPA")
    if host.get("NSSupportsLiveActivities") is not True:
        raise SystemExit("NSSupportsLiveActivities is not enabled")
    ui = app + "Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI"
    if ui not in entries or len(archive.read(ui)) < 100000:
        raise SystemExit("The compiled BloomBox UI is missing/invalid")
    for name in ("AppIcon60x60@2x.png", "AppIcon76x76@2x~ipad.png"):
        if app + name in entries and not archive.read(app + name).startswith(bytes.fromhex("89504e470d0a1a0a")):
            raise SystemExit("Missing the correct BloomBox RGB app icon: " + name)
    from pathlib import Path
    source_root = Path("LiveContainerSwiftUI/Views")
    for item in ("BloomBox/BloomBoxNewsPage.swift", "BloomBox/BloomBoxWidgetViews.swift", "BloomBox/BloomBoxAnimatedWallpaper.swift",
                 "BloomBox/BloomBoxMotionMedia.swift", "BloomBox/BloomBoxIconCustomization.swift",
                 "BloomBox/BloomBoxArtworkLibrary.swift",
                 "BloomBox/BloomBoxFilesView.swift", "BloomBox/BloomBoxFileStore.swift",
                 "BloomBox/BloomBoxHomeChrome.swift", "BloomBox/BloomBoxHomeScreen.swift",
                 "BloomBox/BloomBoxReservedSection.swift", "BloomBox/BloomBoxLauncherPreferences.swift",
                 "BloomBox/BloomBoxJITCoordinator.swift", "BloomBox/BloomBoxJITSetup.swift",
                 "BloomBox/BloomBoxOnDevicePairing.swift",
                 "BloomBox/BloomBoxLauncherRoot.swift"):
        if not (source_root / item).is_file():
            raise SystemExit("Wrong source branch: missing BloomBox UI file " + item)
    home_source = (source_root / "BloomBox/BloomBoxHomeScreen.swift").read_text()
    for expected in ("ManzanaPageWidgets", "LiveBoardHiddenPages", "ManzanaMotionWallpaper", "ManzanaExpiryReminderCenter"):
        if expected not in home_source:
            raise SystemExit("Missing an expected BloomBox UI feature: " + expected)

    if ext.get("CFBundleExecutable") != "ManzanaExpiryWidget":
        raise SystemExit("The widget executable is not declared")
    if ext.get("CFBundleVersion") != host.get("CFBundleVersion"):
        raise SystemExit("Mismatched widget and host bundle versions")
    if not ext.get("CFBundleIdentifier", "").startswith(host.get("CFBundleIdentifier", "") + "."):
        raise SystemExit("Widget bundle identifier is not scoped under BloomBox")
    if ext.get("NSExtension", {}).get("NSExtensionPointIdentifier") != "com.apple.widgetkit-extension":
        raise SystemExit("Missing WidgetKit extension point")
print(f"Validated {ipa.name}: Dynamic Island extension, JIT helper, LiveProcess and SideStore are present.")

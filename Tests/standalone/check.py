"""Offline source checks. Run from any directory, with no signing identity."""
from pathlib import Path
import json
import os
import plistlib
import re
import xml.etree.ElementTree as ET

os.chdir(Path(__file__).resolve().parents[2])
if not __debug__:
    raise RuntimeError("Run without Python optimization")
def read(path):
    return Path(path).read_text(encoding="utf8")

def contains(path, *keys):
    data = read(path)
    for key in keys:
        assert key in data, (path, key)

removed = re.compile(r"SideStore|BloomSign|ManzanaExpiry|RefreshAllIntent|BloomBoxAppleAccount|BloomBoxHostRenewalReminder", re.I)
for path in ("Vendor/BloomSign", "ManzanaExpiryWidget", "SideStoreSupport", ".github/sidelc"):
    assert not Path(path).exists(), path
count = 0
for folder in ("LiveContainer", "LiveContainerSwiftUI", "LiveProcess", "TweakLoader",
               "MultitaskSupport", "ShareExtension", "LaunchAppExtension", "xcconfigs"):
    for p in Path(folder).rglob("*"):
        if p.suffix not in {".swift", ".h", ".m", ".mm", ".plist", ".xcconfig", ".entitlements", ".inc"}:
            continue
        text = read(p)
        if str(p) == "LiveContainer/LCBootstrap.m":
            text = text.replace('isEqualToString:@"builtinSideStore"', "")
        assert not removed.search(text), p
        count += 1
for p in [*Path("Resources").glob("*.lproj/Localizable.strings"), "Resources/Localizable.xcstrings",
          ".github/build_github.sh", "Scripts/build-standalone.sh", "Scripts/bundled-dependencies.json"]:
    assert not removed.search(read(p)) and "dylibify" not in read(p), p
json.loads(read("Resources/Localizable.xcstrings"))
print(f"Checked {count} source and configuration files and the language tables")

pbx = read("LiveContainer.xcodeproj/project.pbxproj")
assert not removed.search(pbx) and "dylibify" not in pbx
ids = set(re.findall(r"(?m)^\s*([A-F0-9]{24}) (?:/\* .*? \*/ )?= \{", pbx))
missing = set(re.findall(r"\b[A-F0-9]{24}\b", pbx)) - ids
assert not missing, missing
targets = set(re.findall(r"/\* (\w+) \*/ = \{\s*isa = PBXNativeTarget;", pbx))
assert targets == {"LiveContainer", "LiveContainerShared", "LiveContainerSwiftUI", "LiveProcess",
                   "LaunchAppExtension", "ShareExtension", "ZSign", "TweakLoader", "TestJITLess"}, targets
for scheme in Path("LiveContainer.xcodeproj/xcshareddata/xcschemes").glob("*.xcscheme"):
    for ref in ET.parse(scheme).iter("BuildableReference"):
        assert ref.attrib["BlueprintIdentifier"] in ids, scheme
for ext in ("LaunchAppExtension", "LiveProcess", "ShareExtension"):
    assert ext + ".appex in Embed" in pbx
assert "Scripts/embed-jit-helper.py" in pbx
for file in ["entitlements.xml", *(f"{e}/{e}.entitlements" for e in ("LaunchAppExtension", "ShareExtension", "LiveProcess"))]:
    assert plistlib.loads(Path(file).read_bytes())["com.apple.security.application-groups"] == ["$(APP_GROUP_BLOOMBOX)"]
contains("xcconfigs/Global.xcconfig", "APP_GROUP_BLOOMBOX = group.com.kdt.livecontainer")
host = plistlib.loads(Path("LiveContainer/Info.plist").read_bytes())
assert {"livecontainer", "bloombox"} <= {s for t in host["CFBundleURLTypes"] for s in t["CFBundleURLSchemes"]}
assert host["BGTaskSchedulerPermittedIdentifiers"] == ["$(PRODUCT_BUNDLE_IDENTIFIER).pairing.*"]
deps = json.loads(read("Scripts/bundled-dependencies.json"))
assert set(deps) == {"Vendor/StikJIT/idevice/libidevice_ffi.a", "Resources/BundledRuntime/LiveExec32.ipa"}
assert all(re.fullmatch("[0-9a-f]{64}", d["sha256"]) for d in deps.values())
print(f"Checked {len(targets)} targets, schemes, extension embedding and dependency pins")

v = "LiveContainerSwiftUI/Views/"
b = v + "BloomBox/BloomBox"
contains("LiveContainerSwiftUI/App/AppDelegate.swift", "beginHostSession()", "removePendingNotificationRequests(withIdentifiers: obsolete)")
contains("LiveContainer/LCBootstrap.m", 'isEqualToString:@"builtinSideStore"', 'removeObjectForKey:@"selectedContainer"')
contains(v + "LCTabView.swift", "LiveBoardRootView()")
contains(b + "LauncherRoot.swift", "typealias LiveBoardRootView = BloomBoxLauncherRootView",
         "LCAppListView(", "BloomBoxWizardFlowView(isPreview: false)")
contains(b + "ProfileScreens.swift", "BloomBoxUpdateView(", "forward(to: 3)", "BBWizardStoreChoice(",
         "BloomBoxWizardLauncherChoiceView(", "finishInitialSetup(")
contains(b + "Updater.swift", "instalador externo", "ni renueva la firma automáticamente")
contains(b + "HomeScreen.swift", "BloomBoxMinimalView(", "ManzanaPageWidgets", "ManzanaMotionWallpaper", "LiveBoardHiddenPages")
contains(v + "AppList/LCAppListView.swift", "BloomBoxGameBoxV2Screen(", "BloomBoxGuestImports.prepareFile(",
         "startAccessingSecurityScopedResource()", "stopAccessingSecurityScopedResource()", "instalador externo")
contains("ShareExtension/ShareExtensionViewModel.swift", "loadPayload(", "authenticateUser()")
contains(v + "Settings/LCSettingsView.swift", "SecureField(", "team == LCSharedUtils.teamIdentifier()",
         "saveGuestCertificate(", "removeGuestCertificate()")
contains("LiveContainer/LCSharedUtils.m", "kSecAttrAccessibleWhenUnlockedThisDeviceOnly", "kSecAttrAccessGroup")
for path in ("LiveContainer/LCSharedUtils.m", "LiveContainerSwiftUI/Utilities/LCUtils.m", v + "Settings/LCSettingsView.swift"):
    assert not re.search(r'"LCCertificate(Password|Data)"', read(path)), path
print("Checked launch, wizard, stores, guest imports, shared content and local credential boundaries")

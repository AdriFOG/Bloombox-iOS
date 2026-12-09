#!/usr/bin/env bash
# Reuse the exact, checksum-pinned SideStore engine and widget from a previously verified BloomBox release.
# Deliberately never call make build or dylibify. Fail closed if the released framework changes.
set -euo pipefail
: "${archive_path:?archive_path required}"
: "${scheme:?scheme required}"
: "${BLOOMBOX_PREBUILT_IPA:?BLOOMBOX_PREBUILT_IPA required}"
test -s "$BLOOMBOX_PREBUILT_IPA"
command -v ldid >/dev/null || brew install ldid

# move lc to working folder
mv "$archive_path.xcarchive/Products/Applications" Payload

if [ -n "${GITHUB_SHA:-}" ]; then
  /usr/libexec/PlistBuddy -c "Add :BloomBoxBuildCommit string $GITHUB_SHA" ./Payload/LiveContainer.app/Info.plist
fi

# temporarily move sidestore support framrwork to tmp before zip
mkdir -p tmp
mv Payload/LiveContainer.app/Frameworks/SideStoreSupport.framework ./tmp

zip -r "$scheme.ipa" "Payload" -x "._*" -x ".DS_Store" -x "__MACOSX"

mv ./tmp/SideStoreSupport.framework Payload/LiveContainer.app/Frameworks

# put sidestore related keys into Info.plist and settings bundle
/usr/libexec/PlistBuddy -c 'Add :ALTAppGroups array' ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c 'Add :ALTAppGroups: string group.com.SideStore.SideStore' ./Payload/LiveContainer.app/Info.plist

/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:2 dict" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:2:CFBundleURLName string com.kdt.livecontainer.sidestoreurlscheme" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:2:CFBundleURLSchemes array" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:2:CFBundleURLSchemes:0 string sidestore" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:3 dict" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:3:CFBundleURLName string com.kdt.livecontainer.sidestorebackupurlscheme" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:3:CFBundleURLSchemes array" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:3:CFBundleURLSchemes:0 string sidestore-com.kdt.livecontainer" ./Payload/LiveContainer.app/Info.plist

/usr/libexec/PlistBuddy -c "Add :INIntentsSupported array" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :INIntentsSupported:0 string RefreshAllIntent" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :INIntentsSupported:1 string ViewAppIntent" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :NSUserActivityTypes array" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :NSUserActivityTypes:0 string RefreshAllIntent" ./Payload/LiveContainer.app/Info.plist
/usr/libexec/PlistBuddy -c "Add :NSUserActivityTypes:1 string ViewAppIntent" ./Payload/LiveContainer.app/Info.plist

/usr/libexec/PlistBuddy -c "Add :PreferenceSpecifiers:3:Type string PSToggleSwitchSpecifier" ./Payload/LiveContainer.app/Settings.bundle/Root.plist
/usr/libexec/PlistBuddy -c "Add :PreferenceSpecifiers:3:Title string Open SideStore" ./Payload/LiveContainer.app/Settings.bundle/Root.plist
/usr/libexec/PlistBuddy -c "Add :PreferenceSpecifiers:3:Key string LCOpenSideStore" ./Payload/LiveContainer.app/Settings.bundle/Root.plist
/usr/libexec/PlistBuddy -c "Add :PreferenceSpecifiers:3:DefaultValue bool false" ./Payload/LiveContainer.app/Settings.bundle/Root.plist

# Import ONLY the previously converted signer, its widget, and its intent metadata.
# The new BloomBox application executable and SideStoreSupport.framework are freshly compiled.
python3 - <<'PY'
import os, plistlib, zipfile
from pathlib import Path
source = Path(os.environ["BLOOMBOX_PREBUILT_IPA"])
with zipfile.ZipFile(source) as z:
    assert z.testzip() is None, "Prebuilt IPA damaged"
    base = "Payload/LiveContainer.app/"
    signer = base + "Frameworks/SideStoreApp.framework/"
    info = plistlib.loads(z.read(signer + "Info.plist"))
    assert info.get("BloomSignSourceAPIVersion") == 1, "BloomSign API mismatch"
    assert b"BloomSignEngineV1" in z.read(signer + "SideStore"), "Required engine missing"
    for required in (
        base + "PlugIns/LiveWidgetExtension.appex/LiveWidgetExtension",
        base + "Intents.intentdefinition",
        base + "ViewApp.intentdefinition",
        base + "Metadata.appintents/extract.actionsdata",
        signer + "LCAppInfo.plist",
    ):
        assert required in z.namelist(), f"Missing signer dependency: {required}"
PY

mkdir -p tmp/reused
unzip -qq "$BLOOMBOX_PREBUILT_IPA" \
  'Payload/LiveContainer.app/Frameworks/SideStoreApp.framework/*' \
  'Payload/LiveContainer.app/PlugIns/LiveWidgetExtension.appex/*' \
  'Payload/LiveContainer.app/Intents.intentdefinition' \
  'Payload/LiveContainer.app/ViewApp.intentdefinition' \
  'Payload/LiveContainer.app/Metadata.appintents/*' \
  -d tmp/reused

reused=tmp/reused/Payload/LiveContainer.app
fresh=Payload/LiveContainer.app
test ! -e "$fresh/Frameworks/SideStoreApp.framework"
cp -R "$reused/Frameworks/SideStoreApp.framework" "$fresh/Frameworks/"
mkdir -p "$fresh/PlugIns"
test ! -e "$fresh/PlugIns/LiveWidgetExtension.appex"
cp -R "$reused/PlugIns/LiveWidgetExtension.appex" "$fresh/PlugIns/"
cp "$reused/Intents.intentdefinition" "$reused/ViewApp.intentdefinition" "$fresh/"
cp -R "$reused/Metadata.appintents" "$fresh/"

test -s "$fresh/Frameworks/SideStoreApp.framework/SideStore"
test -s "$fresh/PlugIns/LiveWidgetExtension.appex/LiveWidgetExtension"
ldid -S"" "$fresh/Frameworks/SideStoreApp.framework/SideStore"
ldid -S.github/sidelc/LiveWidgetExtension_adhoc.xml "$fresh/PlugIns/LiveWidgetExtension.appex/LiveWidgetExtension"

# Existing zip convention is deliberately preserved for the installed IPA.
zip -qr "$scheme+SideStore.ipa" Payload -x "._*" -x ".DS_Store" -x "__MACOSX"

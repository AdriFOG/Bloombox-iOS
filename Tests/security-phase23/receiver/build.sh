#!/bin/bash
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd)"
out="$PWD"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
app=Payload/Receiver.app
mkdir -p "$app"
xcrun --sdk iphoneos swiftc -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" \
  -target arm64-apple-ios16.0 -parse-as-library "$src/Receiver.swift" -o "$app/Receiver"
python3 - <<'END'
import plistlib
with open("Payload/Receiver.app/Info.plist", "wb") as f:
    plistlib.dump(dict(CFBundleExecutable="Receiver", CFBundleName="Receiver",
        CFBundleDisplayName="BloomBox Receiver", CFBundleIdentifier="org.example.bloombox.receiver",
        CFBundlePackageType="APPL", CFBundleShortVersionString="1.0", CFBundleVersion="1",
        MinimumOSVersion="16.0", UIDeviceFamily=[1,2], UILaunchScreen={},
        UIApplicationSceneManifest=dict(UIApplicationSupportsMultipleScenes=False),
        CFBundleDocumentTypes=[dict(CFBundleTypeName="Text", CFBundleTypeRole="Viewer",
            LSItemContentTypes=["public.plain-text"])]), f)
END
zip -qr "$out/BloomBoxReceiver.ipa" Payload
unzip -tq "$out/BloomBoxReceiver.ipa"

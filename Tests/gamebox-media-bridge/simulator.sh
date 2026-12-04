#!/bin/bash
# Run from the BloomBox repository root on a Mac with Xcode and XcodeGen.
set -euo pipefail
repo="$PWD"
suite="$repo/Tests/gamebox-media-bridge"
project="$(mktemp -d)"
trap 'rm -rf "$project"' EXIT
mkdir -p "$project/App" "$project/Tests"
cp "$repo"/LiveContainerSwiftUI/Views/BloomBox/GameBoxMusic{Bridge,Card}.swift "$project/App/"
cp "$suite/MusicFixture.swift" "$project/App/"
cp "$suite/MusicUITests.swift" "$project/Tests/"
cd "$project"
cat > project.yml <<'YAML'
name: MusicFixture
settings:
  base:
    GENERATE_INFOPLIST_FILE: YES
    SWIFT_VERSION: "5.0"
    IPHONEOS_DEPLOYMENT_TARGET: "16.0"
    TARGETED_DEVICE_FAMILY: "1"
targets:
  MusicFixture:
    type: application
    platform: iOS
    sources: [App]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: org.gamebox.tests.music
        INFOPLIST_KEY_UILaunchScreen_Generation: YES
        INFOPLIST_KEY_UIApplicationSceneManifest_Generation: YES
        INFOPLIST_KEY_UISupportedInterfaceOrientations: UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight
  MusicUITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [Tests]
    dependencies:
      - target: MusicFixture
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: org.gamebox.tests.music.ui
        TEST_TARGET_NAME: MusicFixture
schemes:
  MusicFixture:
    build:
      targets:
        MusicFixture: all
    test:
      targets: [MusicUITests]
YAML
xcodegen generate
device="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
for runtime in sorted(devices, reverse=True):
    for d in devices[runtime]:
        if "iOS-" in runtime and d["name"].startswith("iPhone"):
            print(d["udid"])
            raise SystemExit
raise SystemExit("No iPhone simulator runtime")')"
xcodebuild -quiet test -scheme MusicFixture -destination "id=$device" -parallel-testing-enabled NO

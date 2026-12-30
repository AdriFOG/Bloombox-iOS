#!/bin/bash
# Local macOS entry point. No signing, CI, upload or release.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 Tests/standalone/check.py
git submodule update --init --recursive
python3 Scripts/fetch-bundled-dependencies.py
bash Scripts/build-ondevice-pairing.sh
swift Scripts/generate-bloombox-icon.swift
work=$(mktemp -d)
export archive_path="$work/BloomBox.xcarchive"
xcodebuild archive -archivePath "$archive_path" -scheme LiveContainer \
    -project LiveContainer.xcodeproj -sdk iphoneos -arch arm64 -configuration Release \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
if [ "${BLOOM_BARI:-0}" = 1 ]; then
    python3.13 -IB Bari/build.py "$archive_path/Products/Applications/LiveContainer.app"
fi
sh .github/build_github.sh
echo "Local archive retained at $archive_path"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
B=LiveContainerSwiftUI/Views/BloomBox
T=Tests/download-archives
SWIFTC=${SWIFTC:-swiftc}
TMPDIR=${TMPDIR:-/tmp}
P=$(mktemp -d "$TMPDIR/bb-test-XXXXXXXX")
trap 'rm -rf "$P"' EXIT
export TMPDIR="$P"
python3 "$T/fixtures.py" "$P/fixtures"
if [[ "$(uname)" == Linux ]]; then
    bridge="$T/LinuxBridge.h"
    library="-Xlinker -l:libarchive.so.13"
else
    bridge=LiveContainerSwiftUI/Utilities/BloomBoxDownloadArchive.h
    library=-larchive
fi
"$SWIFTC" -parse-as-library "$B/BloomBoxMiniDownloadPolicy.swift" Tests/mini-download/Fixtures.swift -o "$P/policy"
"$P/policy"
"$SWIFTC" -import-objc-header "$bridge" "$B/BloomBoxFileStore.swift" "$B/BloomBoxRPGGameLibrary.swift" \
    "$B/BloomBoxMiniDownloadPolicy.swift" "$B/BloomBoxDownloadArchive.swift" "$T/main.swift" $library -o "$P/archives"
"$P/archives" "$P/fixtures"

#!/bin/sh
# Standalone only. Take an existing unsigned archive, preserving the original.
set -eu
cd "$(dirname "$0")/.."
archive=${archive_path:?Provide archive_path for a local Xcode archive}
case "$archive" in *.xcarchive) ;; *) archive="$archive.xcarchive" ;; esac
out=${BLOOMBOX_OUTPUT:-BloomBox-Standalone.ipa}
test ! -e "$out" || { echo "Refusing to replace $out" >&2; exit 1; }
work=$(mktemp -d "$(dirname "$out")/.standalone.XXXXXX")
trap 'rm -f "$work/check.ipa"; rmdir "$work"' EXIT
python3 Scripts/package-session-preview.py "$archive/Products/Applications/LiveContainer.app" "$work/check.ipa"
python3 Scripts/brand-bloombox-final-ipa.py "$work/check.ipa"
python3 Scripts/verify-bloombox-ipa.py "$work/check.ipa"
ln "$work/check.ipa" "$out"
echo "Unsigned package for external signing: $out"

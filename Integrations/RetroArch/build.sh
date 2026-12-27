#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
K=$(cd "$(dirname "$0")" && pwd)
[[ "$(uname -s)" == Darwin ]]
case "$(uname -m)" in arm64|x86_64) ;; *) exit 1 ;; esac
mkdir -p out
export PYTHONDONTWRITEBYTECODE=1
{
  xcodebuild -version
  xcrun --sdk iphoneos --show-sdk-version
  uname -m
  echo "BloomMetal kit ${GITHUB_SHA:-local}"
  cat "$K/deps.lock"
} | tee out/manifest.txt
python3 -c 'import subprocess; v=subprocess.check_output(["xcrun","--sdk","iphoneos","--show-sdk-version"]).decode(); assert tuple(map(int,v.strip().split(".")[:2])) >= (26,5),v'
python3 -m venv venv
source venv/bin/activate
python -m pip install --disable-pip-version-check -q cmake==3.31.6 ninja==1.11.1.4 meson==1.8.5
if [[ "${1:-}" == --snapshot ]]; then
  python -c 'import sys;sys.path.insert(0,sys.argv[1]);import prepare;[prepare.deps(x) for x in (prepare.KIT/"deps.lock").read_text().splitlines()]' "$K"
else
  python "$K/prepare.py"
  python "$K/package.py" sources
fi
function logged {
  local title="$1"; shift
  echo "Starting $title"
  if ! "$@" > "$title.log" 2>&1; then
     grep -E 'error:|^FAILED:|CMake Error|configure: error|Unknown option' "$title.log" | head -40 || true
     tail -60 "$title.log"
     return 1
  fi
  echo "Completed $title"
}
# Check the frontend first, before expensive C++ work.
logged retroarch xcodebuild -project upstream/pkg/apple/RetroArch_iOS13.xcodeproj \
  -scheme 'RetroArch iOS Release' -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$PWD/DD" -jobs 4 -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= DEVELOPMENT_TEAM= \
  CODE_SIGN_ENTITLEMENTS= IOS_CODE_SIGN_ENTITLEMENTS= ENABLE_USER_SCRIPT_SANDBOXING=NO \
  IOS_BUNDLE_IDENTIFIER=org.adrifog.bloommetal.easyrpg.test \
  ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  IPHONEOS_DEPLOYMENT_TARGET=16.0 COMPILER_INDEX_STORE_ENABLE=NO build
for step in deps intl player; do
   logged "$step" bash "$K/core.sh" "$step"
done
python "$K/package.py" app
(cd out && shasum -a 256 BM-* | tee SHA256SUMS)

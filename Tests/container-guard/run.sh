#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
src=Tests/container-guard
guard=LiveContainer/Tweaks/ContainerGuard
opt="${CG_OPT:--Os}"
echo "Testing ContainerGuard with $opt"
if [[ $(uname) == Darwin ]]; then
  xcrun clang "$opt" -dynamiclib "$src/guest.c" -o "$work/guest.dylib"
  xcrun clang "$opt" "$src/main.c" "$guard/fishhook/fishhook.c" -o "$work/runner"
  xcrun clang "$opt" -fobjc-arc -framework Foundation -framework Security Tests/security-phase23/keychain/main.m -o "$work/keychain"
  "$work/keychain"
  xcrun clang "$opt" -fobjc-arc -framework Foundation "$src/foundation.m" "$guard/ContainerGuard.m" "$guard/CGPaths.c" "$guard/fishhook/fishhook.c" -o "$work/foundation"
  xcrun --sdk iphoneos clang "$opt" -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios16.0 -fobjc-arc -fsyntax-only "$guard/ContainerGuard.m" "$guard/CGPaths.c" "$guard/fishhook/fishhook.c" Tests/security-phase23/keychain/main.m
else
  gcc "$opt" -shared -fPIC "$src/guest.c" -o "$work/guest.dylib"
  gcc "$opt" -Wall -Wextra -Werror -Wno-unknown-pragmas -Wno-deprecated-declarations -rdynamic "$src/main.c" -pthread -ldl -o "$work/runner"
fi
cd "$work"
mkdir -p host/Documents/{Data/Application,Applications/{Mine.app,Other.app},Tweaks} group/LiveContainer
ln -s host/Documents/Data/Application data
mkdir -p data/{A/{Library/Caches,tmp},AB}
touch data/AB/secret data/A/LCContainerInfo.plist
mkdir -p host/Documents/{ROMs/{GBA,GBAX},Saves} data/A/Documents
printf 'rom' >host/Documents/ROMs/GBA/game
touch host/Documents/ROMs/GBAX/other
ln -s "$PWD/host/Documents/ROMs/GBA" "data/A/Documents/BloomBox ROMs - GBA"
ln -s "$PWD/host/Documents/Saves" "data/A/Documents/BloomBox Saves"
ln -s "$PWD/data/AB" host/Documents/ROMs/GBA/escape
ln -s ../AB data/A/link
ln -s A data/alias
ln -s "$PWD/data/A" host/Documents/Tweaks/alias
ln -s ../AB/new data/A/dangling
export HOST_PATH="$PWD/host" GROUP_PATH="$PWD/group" HOME_PATH="$PWD/data/A" BUNDLE_PATH="$PWD/host/Documents/Applications/Mine.app"
export CG_OTHER="$PWD/data/AB/secret" CG_OWN="$PWD/data/A/tmp/fresh"
./runner "$PWD/guest.dylib"
CG_GRANTS=1 ./runner "$PWD/guest.dylib"
if [[ -x ./foundation ]]; then CG_GRANTS=1 LC_HOME_PATH="$HOST_PATH" ./foundation; fi
test "$(cat host/Documents/ROMs/GBA/game)" = rom
# A fresh launch with the same links but no permission must deny access.
./runner "$PWD/guest.dylib"
test ! -e data/AB/new
if [[ -x ./foundation ]]; then LC_HOME_PATH="$HOST_PATH" ./foundation; fi

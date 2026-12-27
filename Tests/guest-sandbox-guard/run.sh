#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
src=Tests/guest-sandbox-guard
guard=LiveContainer/Tweaks/GuestSandboxGuard
cc -Wall -Wextra -Werror -Wno-unused-function -O2 "$src/main.c" -o "$work/policy"
"$work/policy"
# Syntax-check the iOS runtime when an Apple SDK is available. Linux CI still
# proves the portable policy that every hook consults.
if command -v xcrun >/dev/null 2>&1 && xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
  xcrun --sdk iphoneos clang -fsyntax-only -fobjc-arc \
    -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios16.0 \
    -I LiveContainer -I LiveContainer/Tweaks \
    "$guard/GuestSandboxGuard.m" "$guard/GSGPolicy.c"
fi
echo "guest-sandbox-guard: PASS"

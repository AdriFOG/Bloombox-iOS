#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/dist"
PROJECT="$ROOT/BloomGuardTester.xcodeproj"
mkdir -p "$OUT"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
for VARIANT in A B; do
  CONFIG="Tester$VARIANT"
  NAME="BloomGuardTester$VARIANT"
  STAGE="$OUT/$CONFIG"
  rm -rf "$STAGE"
  mkdir -p "$STAGE/products" "$STAGE/Payload"
  echo "== Compilando $CONFIG (sin firmar) =="
  if ! xcodebuild -project "$PROJECT" -target BloomGuardTester \
      -configuration "$CONFIG" -sdk iphoneos \
      ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
      CONFIGURATION_BUILD_DIR="$STAGE/products" \
      OBJROOT="$STAGE/obj" SYMROOT="$STAGE/sym" \
      build > "$STAGE/build.log" 2>&1; then
    tail -n 140 "$STAGE/build.log"
    exit 1
  fi
  APP="$STAGE/products/$NAME.app"
  test -d "$APP"
  EXEC=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist")
  BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
  EXPECTED="dev.bloomguard.tester.$(echo "$VARIANT" | tr '[:upper:]' '[:lower:]')"
  test "$BUNDLE" = "$EXPECTED"
  test -f "$APP/$EXEC"
  cp -R "$APP" "$STAGE/Payload/"
  (cd "$STAGE" && /usr/bin/zip -q -r "$OUT/BloomGuard-Tester-$VARIANT.ipa" Payload)
  /usr/bin/unzip -tq "$OUT/BloomGuard-Tester-$VARIANT.ipa" | tail -n 2
  echo "OK: $OUT/BloomGuard-Tester-$VARIANT.ipa (bundle $BUNDLE)"
done
shasum -a 256 "$OUT/"*.ipa

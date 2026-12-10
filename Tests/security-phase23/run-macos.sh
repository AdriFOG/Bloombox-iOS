#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
test "$(uname -s)" = Darwin
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT
xcrun clang -fobjc-arc -Wno-deprecated-declarations -framework Foundation -framework Security \
  Tests/security-phase23/keychain/main.m -o "$test_dir/keychain"
"$test_dir/keychain"
xcrun swiftc ShareExtension/ShareInputPolicy.swift Tests/security-phase23/share/main.swift -o "$test_dir/share"
"$test_dir/share"
xcrun swiftc ShareExtension/BloomBoxJITScriptSafety.swift Tests/security-phase23/script/main.swift -o "$test_dir/script"
"$test_dir/script"
xcrun swiftc -import-objc-header ShareExtension/ShareStagingCopy.h ShareExtension/ShareInputPolicy.swift ShareExtension/ShareStaging.swift Tests/security-phase23/staging/main.swift -o "$test_dir/staging"
"$test_dir/staging"
xcrun swiftc LiveContainerSwiftUI/Utilities/BloomBoxKeychainReview.swift Tests/security-phase23/keychain-review/main.swift -o "$test_dir/keychain-review"
"$test_dir/keychain-review"

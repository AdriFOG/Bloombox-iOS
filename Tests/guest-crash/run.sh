#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
{
  printf 'import Foundation\nimport CoreFoundation\n'
  sed -n '/^\/\/ BEGIN Foundation-only guest crash report parser/,/^\/\/ END Foundation-only guest crash report parser/p' MultitaskSupport/MultitaskAppWindow.swift |
    sed '/^    static func read(_ url: URL/,/^    static func decode/{ /^    static func decode/!d; }'
} >"$work/Parser.swift"
"${SWIFTC:-swiftc}" "$work/Parser.swift" Tests/guest-crash/main.swift -o "$work/tests"
"$work/tests"

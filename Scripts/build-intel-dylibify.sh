#!/bin/bash
set -euo pipefail
BUILD_ROOT="$2"
git -C "$1" show 5daf713df9fb07724510490c88aa8e00061be14a:main.m > "$BUILD_ROOT/dylibify.m"
python3 - "$BUILD_ROOT/dylibify.m" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
assert s.count("NSError *error;") == 1
s = s.replace("NSError *error;", "NSError *error = nil;")
old = "malloc(sizeof(struct dylib_command) + [@(target) lastPathComponent].length + 18)"
assert s.count(old) == 1
p.write_text(s.replace(old, "calloc(1, size)"))
PY
xcrun --sdk macosx clang -arch x86_64 -O2 -fobjc-arc -framework Foundation "$BUILD_ROOT/dylibify.m" -o "$BUILD_ROOT/dylibify-intel"
file "$BUILD_ROOT/dylibify-intel"
xcrun lipo -verify_arch x86_64 "$BUILD_ROOT/dylibify-intel"

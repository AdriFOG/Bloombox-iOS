#!/bin/bash
# Local Linux tests. No network, external scripts, Xcode archive or device needed.
set -euo pipefail
cd "$(dirname "$0")/../.."
src=LiveContainerSwiftUI/BloomRuntime
tests=Tests/BloomRuntime
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work"/{stub,python,missing,empty}
swiftc -frontend -parse "$src"/*.swift LiveContainerSwiftUI/Views/BloomBox/BloomBoxModulesAndJIT.swift
python3 "$tests/check.py"
test_entry() {
    local mode="$1"
    shift
    swiftc -swift-version 5 -parse-as-library -import-objc-header "$src/BRPython.h" \
        "$src/BRCapabilities.swift" "$tests/CapabilitiesTests.swift" \
        "$src/BRCatalog.swift" "$src/BRPage.swift" "$tests/Entry.swift" "$work/$mode.o" "$@" -o "$work/$mode-run"
    # Neither ambient Python paths nor the working directory are bundle resources.
    (cd "$work" && PYTHONPATH="$OLDPWD/Experimental/BloomRuntime" PYTHONHOME="/unavailable" \
        "./$mode-run" "$mode" "$work/$mode")
}
cc -std=c11 -Wall -Wextra -Werror -c "$src/BRPython.c" -o "$work/stub.o"
test_entry stub
if [ "${BR_STUB_ONLY:-0}" != 1 ]; then
    : "${BR_TEST_STDLIB:=$(python3.13 -I -B -c 'import sysconfig; print(sysconfig.get_path("stdlib"))')}"
    : "${BR_PY_CFLAGS:=$(python3.13-config --includes)}"
    : "${BR_PY_LIBS:=$(python3.13-config --embed --ldflags)}"
    read -ra includes <<< "$BR_PY_CFLAGS"
    read -ra libs <<< "$BR_PY_LIBS"
    mkdir -p "$work/broken/bloomruntime_catalog"
    cp Experimental/BloomRuntime/bloomruntime_catalog/__init__.py "$work/broken/bloomruntime_catalog/"
    printf '[{"invalid":true}]' > "$work/broken/bloomruntime_catalog/public.json"
    for mode in missing broken python; do
        root="$PWD/Experimental/BloomRuntime"
        if [ "$mode" = missing ]; then root="$work/empty"; fi
        if [ "$mode" = broken ]; then root="$work/broken"; fi
        cc -std=c11 -Wall -Wextra -Werror "${includes[@]}" -DBLOOMRUNTIME_PY313=1 -DBR_LINUX_TEST=1 \
            "-DBR_TEST_BUNDLE=\"$root\"" "-DBR_TEST_STDLIB=\"$BR_TEST_STDLIB\"" \
            -c "$src/BRPython.c" -o "$work/$mode.o"
        test_entry "$mode" "${libs[@]}"
    done
    cc -std=c11 -Wall -Wextra -Werror "${includes[@]}" -I"$src" "$tests/Ownership.c" "$work/python.o" "${libs[@]}" -o "$work/ownership"
    "$work/ownership"
    for card in garden orbit tempo; do cmp "$work/stub/$card.html" "$work/python/$card.html"; done
    echo "PASS identical synthetic details"
fi
if [ "${BR_BROWSER:-0}" = 1 ]; then
    python3 "$tests/browser.py" "$work/stub"
    if [ -f "$work/python/catalog.html" ]; then python3 "$tests/browser.py" "$work/python"; fi
fi

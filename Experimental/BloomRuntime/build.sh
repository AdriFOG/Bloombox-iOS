#!/bin/bash
# Only the self-contained read-only demo, with no project build phases or submodules.
set -euo pipefail
cd "$(dirname "$0")/../.."
demo=Experimental/BloomRuntime
src=LiveContainerSwiftUI/BloomRuntime
hostpython=$(command -v python3.13)
"$hostpython" -IB Tests/BloomRuntime/check.py
sdk="$1"
work=$(mktemp -d)
case "$sdk" in
    iphoneos) arch=arm64; platform=iPhoneOS; triple=arm64-apple-ios16.0 ;;
    iphonesimulator)
        arch=$(uname -m); platform=iPhoneSimulator; triple=$arch-apple-ios16.0-simulator
        id=$(xcrun simctl list devices available -j | "$hostpython" -Ic '
import sys,json
devices = json.load(sys.stdin)["devices"]
print(next((d["udid"] for k in sorted(devices,reverse=True) if ".iOS-" in k
            for d in devices[k] if d["name"].startswith("iPhone")), ""))')
        if [ -z "$id" ]; then
            echo "::warning::No iPhone simulator available. Entry untested."
            exit 0
        fi
        echo "Simulator $id ($arch)"
        xcrun simctl boot "$id" || echo "Checking whether already booted after compilation"
        ;;
    *) exit 2 ;;
esac
xcodebuild -version
sdkpath=$(xcrun --sdk "$sdk" --show-sdk-path)
url=https://www.python.org/ftp/python/3.13.18/Python-3.13.18.tar.xz
sha=abb0102e6d4ae027509bcb82327d9dd85515b44a3ba8ad538cfc5e9847029f68
curl -fsS --retry 3 --proto '=https' "$url" -o "$work/source.tar.xz"
echo "$sha  $work/source.tar.xz" | shasum -a 256 -c -
mkdir -p "$work/src"
tar -xJf "$work/source.tar.xz" -C "$work/src" --strip-components=1
echo "Building official CPython 3.13.18 for $triple"
set +e
(
    cd "$work/src"
    export PATH="$work/src/iOS/Resources/bin:/usr/bin:/bin:/usr/sbin:/sbin:/Library/Apple/usr/bin"
    set -e
    ./configure --enable-framework="$work/ios" --host="$triple" --build="$(uname -m)-apple-darwin" \
        --with-build-python="$hostpython" --without-ensurepip --disable-test-modules
    make -j4 Python.framework/Python
    make frameworkinstallmobileheaders
) > "$work/build.log" 2>&1
result=$?
set -e
if [ "$result" != 0 ]; then
    grep -E 'error:|[Uu]ndefined symbols|not found|failed|Error [0-9]' "$work/build.log" | tail -30 || true
    tail -25 "$work/build.log"
    exit 1
fi
app="$work/Payload/BloomRuntime.app"
fw="$app/Frameworks/Python.framework"
mkdir -p "$fw"
cp "$work/ios/Python.framework/"{Info.plist,Python} "$fw/"
"$hostpython" -IB "$demo/package.py" stage "$work/src" "$app" "$platform"
exe="$app/BloomRuntimeDev"
xcrun --sdk "$sdk" clang -target "$triple" -isysroot "$sdkpath" -F"$work/ios" \
    -DBLOOMRUNTIME_PY313=1 -O2 -c "$src/BRPython.c" -o "$work/BRPython.o"
xcrun --sdk "$sdk" swiftc -sdk "$sdkpath" -target "$triple" -swift-version 5 -O \
    -parse-as-library -module-name BloomRuntime -DBR_EXPERIMENT -import-objc-header "$src/BRPython.h" \
    -F "$work/ios" -framework Python -framework WebKit -framework SwiftUI -framework CoreFoundation \
    -Xlinker -rpath -Xlinker @executable_path/Frameworks "$src"/*.swift "$demo/DemoApp.swift" \
    "$work/BRPython.o" -o "$exe"
plutil -lint "$app/Info.plist" "$fw/Info.plist"
for binary in "$exe" "$fw/Python"; do
    lipo "$binary" -verify_arch "$arch"
    xcrun vtool -show-build "$binary"
done
otool -L "$exe" | grep -F '@rpath/Python.framework/Python'
nm -gU "$fw/Python" | grep -F '_Py_InitializeFromConfig'
if [ "$sdk" = iphoneos ]; then
    ipa="$PWD/BloomRuntime-Experimental.ipa"
    (cd "$work" && COPYFILE_DISABLE=1 zip -qry "$ipa" Payload)
    unzip -tq "$ipa"
    "$hostpython" -IB "$demo/package.py" verify "$ipa" "$GITHUB_SHA" "$work/src"
    shasum -a 256 BloomRuntime-Experimental.ipa | tee BloomRuntime-Experimental.ipa.sha256
else
    "$hostpython" -Ic 'import subprocess,sys
subprocess.run(["xcrun", "simctl", "bootstatus", sys.argv[1], "-b"], timeout=300, check=True)' "$id"
    xcrun simctl install "$id" "$app"
    # Capture the Simulator's console on the host. A host temp path passed as
    # --stdout is not reliably visible to the simulated process.
    console="$work/console.log"
    xcrun simctl launch --console "$id" com.adrifog.bloomruntime.experimental > "$console" 2>&1 &
    connection=$!
    for attempt in {1..150}; do
        if grep -F 'BR_SIMULATOR_OK CPython 3.13.18 + WebKit' "$console"; then
            xcrun simctl terminate "$id" com.adrifog.bloomruntime.experimental
            wait "$connection" || true
            exit 0
        fi
        kill -0 "$connection" 2>/dev/null || break
        sleep 1
    done
    tail -n 30 "$console"
    exit 1
fi

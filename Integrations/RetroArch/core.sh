#!/bin/bash
# GPL-3.0-or-later. Run in the isolated work directory after prepare.py.
set -euo pipefail
K="$(cd "$(dirname "$0")" && pwd)"
P="$PWD/prefix"
D="$PWD/deps"
JOBS=4
mkdir -p build intl "$P/include" "$P/lib"
export PKG_CONFIG_PATH="$P/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PKG_CONFIG_PATH"
base=(-G Ninja -DCMAKE_INSTALL_PREFIX="$P" -DCMAKE_PREFIX_PATH="$P" -DCMAKE_INSTALL_LIBDIR=lib
      -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON)
host=()
cross=()
flags="-fPIC -O2"
if [[ "$(uname)" == Darwin ]]; then
   sdk=$(xcrun --sdk iphoneos --show-sdk-path)
   base+=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_SYSROOT="$sdk"
      -DCMAKE_OSX_DEPLOYMENT_TARGET=16.0 -DCMAKE_FIND_ROOT_PATH="$P;$sdk"
      -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY
      -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER
      -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY)
   export CC="$(xcrun -f clang)" CXX="$(xcrun -f clang++)"
   flags="$flags -arch arm64 -isysroot $sdk -miphoneos-version-min=16.0"
   host=(--host=aarch64-apple-darwin --build="$(uname -m)-apple-darwin$(uname -r)")
   cat > build/ios.ini <<EOF
[binaries]
c = '$CC'
ar = 'ar'
strip = 'strip'
[host_machine]
system = 'darwin'
cpu_family = 'aarch64'
cpu = 'arm64'
endian = 'little'
[properties]
needs_exe_wrapper = true
[built-in options]
c_args = ['-arch','arm64','-isysroot','$sdk','-miphoneos-version-min=16.0']
c_link_args = ['-arch','arm64','-isysroot','$sdk','-miphoneos-version-min=16.0']
EOF
   cross=(--cross-file build/ios.ini)
else
   # For local source-validation only. Packaging refuses non-iOS binaries.
   export CC=cc CXX=c++
   base+=(-DCMAKE_CXX_FLAGS_RELEASE="-O0 -DNDEBUG")
fi

build_static() {
   local name="$1" src="$2"
   shift 2
   cmake -S "$src" -B "build/$name" "${base[@]}" "$@"
   cmake --build "build/$name" --parallel "$JOBS" --target install
}

configure_static() {
   local name="$1"
   shift
   mkdir -p "build/$name"
   (cd "build/$name"
    CFLAGS="$flags" LDFLAGS="$flags" "$D/$name/configure" "${host[@]}" \
      --prefix="$P" --disable-shared --enable-static "$@"
    make -j"$JOBS"
    make install)
}

if [[ "$1" == intl ]]; then
   cp "$K/intl.cmake" intl/CMakeLists.txt
   build_static intl intl -DICU="$D/icu/source" -DCMAKE_CXX_FLAGS_RELEASE="-O1 -DNDEBUG"
elif [[ "$1" == deps ]]; then
   "$CC" $flags -c "$D/inih/ini.c" -o build/ini.o
   ar rcs "$P/lib/libinih.a" build/ini.o
   cp "$D/inih/ini.h" "$P/include/"
   build_static fmt "$D/fmt" -DFMT_TEST=OFF -DFMT_DOC=OFF
   build_static png "$D/png" -DPNG_FRAMEWORK=OFF -DPNG_SHARED=OFF -DPNG_TESTS=OFF -DPNG_TOOLS=OFF -DPNG_HARDWARE_OPTIMIZATIONS=OFF
   build_static json "$D/json" -DJSON_BuildTests=OFF
   build_static ogg "$D/ogg" -DBUILD_TESTING=OFF -DBUILD_FRAMEWORK=OFF
   build_static vorbis "$D/vorbis" -DBUILD_FRAMEWORK=OFF
   meson setup build/pixman "$D/pixman" "${cross[@]}" --prefix="$P" --libdir=lib \
     --buildtype=release --default-library=static -Da64-neon=disabled -Dtests=disabled \
     -Ddemos=disabled -Dlibpng=disabled -Dgtk=disabled -Dopenmp=disabled
   ninja -C build/pixman -j"$JOBS" install
   configure_static speex --disable-sse --disable-neon --disable-examples
   configure_static mpg --with-cpu=generic --disable-fifo --disable-ipv6 --disable-network \
     --disable-int-quality --with-default-audio=dummy --disable-components --enable-libmpg123
elif [[ "$1" == player ]]; then
   cmake -S er -B build/er "${base[@]}" -DPLAYER_TARGET_PLATFORM=libretro \
      -DBUILD_SHARED_LIBS=ON -DPLAYER_BUILD_LIBLCF=ON -DLIBLCF_WITH_XML=OFF -DLIBLCF_WITH_ICU=ON \
      -DICU_ROOT="$P" -DPLAYER_ENABLE_TESTS=OFF -DPLAYER_WITH_FREETYPE=OFF \
      -DPLAYER_WITH_LHASA=OFF -DPLAYER_WITH_LIBSNDFILE=OFF -DPLAYER_WITH_OPUS=OFF \
      -DPLAYER_WITH_WILDMIDI=OFF -DPLAYER_WITH_FLUIDSYNTH=OFF -DPLAYER_WITH_FLUIDLITE=OFF \
      -DPLAYER_WITH_XMP=OFF -DPLAYER_AUDIO_RESAMPLER=speexdsp -DPLAYER_WITH_OGGVORBIS=ON \
      -DPLAYER_WITH_MPG123=ON -DPLAYER_ENABLE_DRWAV=ON -DPLAYER_VERSION_APPEND=libretro
   cmake --build build/er --target easyrpg_libretro --parallel "$JOBS"
else
   exit 2
fi

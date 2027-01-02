#!/bin/bash
# build-native.sh: builds Prism and the Script Extender for the Mac into build/macos/se-build, what tools/build-native.ps1
# does on Windows. The first run fetches the outside libraries and takes some minutes, the next ones compile what has
# changed. Then: tools/macos/build-app.sh for the installer app, tools/macos/start-game.sh to try it.
# Needs Apple's Command Line Tools (xcode-select --install) and CMake 3.24 or newer; CMAKE=<path> names one outside the
# PATH, JOBS=<number> how many files are compiled side by side (about 1 GB of memory each).
set -euo pipefail
. "$(dirname "$0")/paths.sh"
[ -x "$CMAKE" ] || { echo "CMake is missing. Get it from https://cmake.org/download/ or set CMAKE=<path to cmake>." >&2; exit 1; }
[ -f "$R/external/prism/CMakeLists.txt" ] || git -C "$R" submodule update --init external/prism
"$CMAKE" -S "$R/external/prism" -B "$B/prism" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DPRISM_ENABLE_GDEXTENSION=OFF -DPRISM_ENABLE_DEMOS=OFF -DPRISM_ENABLE_TESTS=OFF
"$CMAKE" --build "$B/prism" -j "$JOBS"
"$P/macos/pull-externals.sh"
"$CMAKE" -S "$P/macos" -B "$B/se-build" -DPRISM="$R/external/prism/include;$B/prism/generated/include"
"$CMAKE" --build "$B/se-build" -j "$JOBS"
cp "$(find "$B/prism" -name 'libprism*.dylib' -type f | head -1)" "$B/se-build/libprism.dylib"
ls -l "$B/se-build/"*.dylib

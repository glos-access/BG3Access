# paths.sh: where the scripts for the Mac find things; sourced. R: this repository, B: its build folder for the Mac,
# P: the Script Extender with the Mac port. That is the submodule as soon as its commit has the folder macos/, and until
# then a checkout of the port in build/macos/se-port. BG3ACCESS_SE names another one.
R=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd); B=$R/build/macos
P=${BG3ACCESS_SE:-$R/external/bg3se}; [ -d "$P/macos" ] || P=$B/se-port
if [ ! -d "$P/macos" ]; then
    echo "The Script Extender in external/bg3se has no Mac port. Check one out that has: git submodule update --init, or git clone it into $B/se-port." >&2; exit 1
fi
# CMake from the PATH, or Kitware's macOS archive unpacked into build/macos/tools/cmake (it needs no installation).
CMAKE=${CMAKE:-$(command -v cmake || ls "$B"/tools/cmake/*/CMake.app/Contents/bin/cmake 2>/dev/null | tail -1 || true)}; export CMAKE
JOBS=${JOBS:-$(sysctl -n hw.perflevel0.physicalcpu)}; export JOBS

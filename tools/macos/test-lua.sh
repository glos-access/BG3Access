#!/bin/bash
# test-lua.sh [part of a name ...]: the Lua tests of tests/native/CMakeLists.txt on a Mac, side by side; a few seconds.
# Builds the extender's Lua dialect for it. The C++ tests there need Windows; the Mac has its own in probes/macos/checks.sh.
. "$(dirname "$0")/paths.sh"; L=$P/External/lua/src; O=$B/lua-tests; mkdir -p "$O" "$R/build/native"; cd "$R" || exit 1
[ -d "$L" ] || { echo "The outside libraries are missing: run tools/macos/build-native.sh first" >&2; exit 1; }
if [ ! -x "$O/lua-check" ] || [ tests/native/lua-host.cpp -nt "$O/lua-check" ]; then
    clang++ -w -O1 -DLUA_USE_POSIX -I "$L" -x c++ $(ls "$L"/*.c | grep -vE '/(lua|luac|ltests)\.c$') tests/native/lua-host.cpp -o "$O/lua-check" || exit 1
fi
tests=$(grep -oE 'tests/[a-z-]+\.lua' tests/native/CMakeLists.txt | sort -u)
[ $# -eq 0 ] || tests=$(echo "$tests" | grep -E "$(IFS='|'; echo "$*")")
echo "$tests" | xargs -P "$JOBS" -I {} sh -c 'if "$1/lua-check" "$2" . > "$1/$(basename "$2").txt" 2>&1; then echo "ok $2"; else echo "FAIL $2: $(tail -1 "$1/$(basename "$2").txt" | cut -c1-200)"; fi' - "$O" {} | sort > "$O/result"
grep -v '^ok ' "$O/result"; echo "$(grep -c '^ok ' "$O/result") passed, $(grep -vc '^ok ' "$O/result") failed"
! grep -qv '^ok ' "$O/result"

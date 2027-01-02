#!/bin/bash
# checks.sh: builds and runs all checks of the Mac port that need no game, side by side; one line each, about a minute.
# The output of each stays in build/macos/checks.
. "$(dirname "$0")/port-flags.sh"; T=$P/macos/tests; D=$E/lua/src; O=$B/checks; mkdir -p "$O"/{stub/Extender/Shared,stub/CoreLib,lua,home}
: > "$O/stub/Extender/Shared/Utils.h"; : > "$O/stub/CoreLib/Wrappers.h"
printf '#pragma once\n#include <%s>\n' algorithm > "$O/stub/stdafx.h"
printf '#include <%s>\n' array atomic chrono cstdint cstdio cstdlib cstring functional map memory mutex optional string string_view thread unordered_map unordered_set vector >> "$O/stub/stdafx.h"
cxx() { clang++ -std=c++20 -w "$@"; }
hook() { cxx -O2 "$T/hook-test.cpp" "$P/macos/Hook.cpp" -o hook-test && ./hook-test; }
platform() { cxx -fms-extensions -I "$P/macos/compat" -I "$P" "$T/platform-test.cpp" "$P/macos/Platform.cpp" -o platform-test && ./platform-test; }
symbols() { cxx -O2 "$T/symbols-test.cpp" "$P/macos/Symbols.cpp" -o symbols-test && ./symbols-test; }
modifiers() { cxx -I "$P" "$T/modifiers-test.cpp" -o modifiers-test && ./modifiers-test; }
keylabels() { cxx -fobjc-arc -fms-extensions -I "$P" -I "$P/BG3Extender" -I "$E/SDL/include" "$T/keylabels-test.mm" "$P/macos/KeyLabels.mm" \
  -framework AppKit -framework Carbon -o keylabels-test && ./keylabels-test; }
folder() { cxx -I "$P" "$T/folder-test.cpp" "$P/macos/ExtenderFolder.cpp" -o folder-test && ./folder-test; }
crash() { cxx -O1 -I stub -I "$P" "$T/crash-test.cpp" "$P/macos/CrashReporting.cpp" -o crash-test && ./crash-test; }
speech() { cxx -dynamiclib "$T/fake-prism.cpp" -o libprism.dylib && cxx -fms-extensions -DBG3SE_MACOS -I "$P/macos" -I "$P" -I "$P/BG3Extender" \
  -I "$B/prism/generated/include" -I "$R/external/prism/include" "$T/speech-test.cpp" "$P/macos/Speech.cpp" -o speech-test && ./speech-test; }
lua-locale() { local f; for f in $(ls "$D"/*.c | grep -vE '/(lua|luac)\.c$'); do
    clang++ -w -O1 -DLUA_USE_MACOSX -I "$D" -x c++ -include "$P/macos/compat/lua-locale.h" -c "$f" -o "lua/$(basename "$f").o" || return 1; done
  clang++ -w -O1 -DLUA_USE_MACOSX -I "$D" -std=c++20 "$T/lua-locale-test.cpp" lua/*.o -o lua-locale-test && ./lua-locale-test; }
files() { cxx "$R/tests/macos/files-test.cpp" -lcompression -o files-test && ./files-test; }
installer() { python3 "$R/tests/macos/installer-test.py"; }
moved-members() { "$R/probes/macos/moved-members.sh"; }
one() { if ( cd "$O" && "$1" ) > "$O/$1.txt" 2>&1; then echo "ok $1: $(tail -1 "$O/$1.txt" | cut -c1-150)"; else echo "FAIL $1: $(tail -2 "$O/$1.txt" | tr '\n' ' ' | cut -c1-300)"; fi; }
for name in ${*:-hook platform symbols modifiers keylabels folder crash speech lua-locale files installer moved-members}; do one "$name" & done; wait
